const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawn } = require('node:child_process');

function invoke(hookPath, payload, fallbackState = 'idle', env = undefined, source = 'claude') {
  return new Promise((resolve, reject) => {
    const args = [hookPath, fallbackState];
    if (source === 'codex') args.push('codex');
    const child = spawn(process.execPath, args, {
      stdio: ['pipe', 'ignore', 'pipe'],
      env: { ...process.env, CLAUDE_CODE_ENTRYPOINT: '', CLAUDE_CODE_EXECPATH: '', ORCA_AGENT_SESSION_ID: '', ORCA_TERMINAL_HANDLE: '', ...env }
    });
    let stderr = '';
    child.stderr.on('data', (chunk) => { stderr += chunk; });
    child.on('error', reject);
    child.on('exit', (code) => code === 0 ? resolve() : reject(new Error(stderr || `exit ${code}`)));
    child.stdin.end(JSON.stringify(payload));
  });
}

// Windows 는 잠금 폴더 「삭제 대기」 때문에 가끔만 놓친다(2026-11-03 CI 에서 한 번 16개 중 15개).
// 한 번으로는 잘 안 잡혀서 Windows 에서는 다섯 번 돌린다.
test('keeps concurrent Claude sessions instead of losing the last writer', async () => {
  const rounds = process.platform === 'win32' ? 5 : 1;
  for (let round = 0; round < rounds; round += 1) {
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'reto-hook-'));
    const hookPath = path.join(directory, 'hook.cjs');
    fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);
    const count = 16;
    await Promise.all(Array.from({ length: count }, (_, index) => invoke(hookPath, {
      hook_event_name: index % 3 === 0 ? 'PermissionRequest' : 'UserPromptSubmit',
      session_id: `session-${index}`,
      cwd: `/tmp/project-${index}`,
      prompt: `작업 ${index}`
    }, 'running')));

    const registry = JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8'));
    assert.equal(Object.keys(registry.sessions).length, count, `${round + 1}번째`);
    assert.equal(registry.sessions['session-0'].state, 'waiting');
    assert.equal(registry.sessions['session-1'].displayTitle, '작업 1');
  }
});

// 잠깐 못 읽은 기록을 「없음」으로 보면 빈 기록으로 덮어써 모든 세션이 사라진다. 권한을 막아 읽기 거절을 만든다.
// Windows 는 chmod 로 읽기를 막을 수 없어 맥·리눅스에서만 돈다.
test('a registry that cannot be read is left alone instead of being overwritten as empty', { skip: process.platform === 'win32' && 'chmod 로 읽기를 막을 수 없다' }, async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'retto-hook-locked-'));
  const hookPath = path.join(directory, 'hook.cjs');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);
  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 'kept', prompt: '지워지면 안 되는 세션' }, 'running');
  const registryPath = path.join(directory, 'sessions.json');
  const before = fs.readFileSync(registryPath, 'utf8');
  fs.chmodSync(registryPath, 0o000);
  try {
    await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 'newcomer', prompt: '읽기가 막힌 동안 온 요청' }, 'running');
  } finally {
    fs.chmodSync(registryPath, 0o644);
  }
  assert.equal(fs.readFileSync(registryPath, 'utf8'), before);
});

test('stores Codex beside Claude and keeps the raw thread id for deep links', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'retto-hook-codex-'));
  const hookPath = path.join(directory, 'hook.cjs');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);

  await invoke(hookPath, {
    hook_event_name: 'UserPromptSubmit',
    session_id: 'thread-same',
    cwd: '/tmp/codex-project',
    prompt: '코덱스 작업'
  }, 'running', {}, 'codex');
  await invoke(hookPath, {
    hook_event_name: 'UserPromptSubmit',
    session_id: 'thread-same',
    cwd: '/tmp/claude-project',
    prompt: '클로드 작업'
  }, 'running');

  const sessions = JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8')).sessions;
  assert.equal(Object.keys(sessions).length, 2);
  assert.equal(sessions['codex:thread-same'].rawSessionId, 'thread-same');
  assert.equal(sessions['codex:thread-same'].source, 'codex');
  assert.equal(sessions['codex:thread-same'].client, 'codex');
  assert.equal(sessions['codex:thread-same'].displayTitle, '코덱스 작업');
  assert.equal(sessions['thread-same'].source, 'claude');
});

test('does not let a Codex worker rollout replace its parent task', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'retto-hook-codex-worker-'));
  const hookPath = path.join(directory, 'hook.cjs');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);
  const parentTranscript = path.join(directory, 'rollout-parent.jsonl');
  const workerTranscript = path.join(directory, 'rollout-parent_12345678-1234-1234-1234-123456789abc.jsonl');
  fs.writeFileSync(parentTranscript, '');
  fs.writeFileSync(workerTranscript, '');

  await invoke(hookPath, {
    hook_event_name: 'UserPromptSubmit', session_id: 'parent', transcript_path: parentTranscript,
    prompt: '스킨을 추가해줘'
  }, 'running', {}, 'codex');
  await invoke(hookPath, {
    hook_event_name: 'PostToolUse', session_id: 'parent', transcript_path: workerTranscript,
    tool_name: 'Bash'
  }, 'running', {}, 'codex');

  const session = registry(directory)['codex:parent'];
  assert.equal(session.transcriptPath, parentTranscript);
  assert.equal(session.toolName, '');
});

test('Codex internal session lifecycle events never create registry or legacy state', async () => {
  for (const source of [
    { subagent: { other: 'guardian' } },
    { subagent: { spawn: { parent_thread_id: 'parent' } } },
    'subagent'
  ]) {
    const directory = freshHook('retto-hook-codex-internal-');
    const hookPath = path.join(directory, 'hook.cjs');
    // Guardian sessions use ordinary rollout filenames, so the filename alone cannot identify them.
    const transcriptPath = path.join(directory, 'rollout-2026-10-16T12-00-00-guardian.jsonl');
    fs.writeFileSync(transcriptPath, `${JSON.stringify({ type: 'session_meta', payload: { source } })}\n`);

    for (const event of ['SessionStart', 'UserPromptSubmit', 'PostToolUse', 'PermissionRequest', 'Stop', 'SessionEnd']) {
      await invoke(hookPath, {
        hook_event_name: event,
        session_id: 'internal',
        transcript_path: transcriptPath,
        prompt: 'Review this tool call',
        last_assistant_message: 'Guardian review complete'
      }, 'running', {}, 'codex');
      assert.equal(fs.existsSync(path.join(directory, 'sessions.json')), false, `${event}: ${JSON.stringify(source)}`);
      assert.equal(fs.existsSync(path.join(directory, 'state.json')), false, `${event}: ${JSON.stringify(source)}`);
    }
  }
});

test('recognizes Codex internal metadata after more than 64KiB of session instructions', async () => {
  const directory = freshHook('retto-hook-codex-large-metadata-');
  const hookPath = path.join(directory, 'hook.cjs');
  const transcriptPath = path.join(directory, 'rollout-guardian.jsonl');
  const metadata = JSON.stringify({
    type: 'session_meta',
    payload: {
      base_instructions: { text: '가'.repeat(60000) },
      source: { subagent: { other: 'guardian' } }
    }
  });
  assert.ok(Buffer.byteLength(metadata.slice(0, metadata.indexOf('"source"'))) > 65536);
  fs.writeFileSync(transcriptPath, `${metadata}\n`);

  await invoke(hookPath, {
    hook_event_name: 'Stop', session_id: 'large-internal', transcript_path: transcriptPath
  }, 'waving', {}, 'codex');

  assert.equal(fs.existsSync(path.join(directory, 'sessions.json')), false);
  assert.equal(fs.existsSync(path.join(directory, 'state.json')), false);
});

test('a Guardian rollout cannot update an existing parent record or legacy state', async () => {
  const directory = freshHook('retto-hook-codex-guardian-parent-');
  const hookPath = path.join(directory, 'hook.cjs');
  const parentTranscript = path.join(directory, 'rollout-parent.jsonl');
  const guardianTranscript = path.join(directory, 'rollout-guardian.jsonl');
  fs.writeFileSync(parentTranscript, `${JSON.stringify({ type: 'session_meta', payload: { source: 'vscode' } })}\n`);
  fs.writeFileSync(guardianTranscript, `${JSON.stringify({
    type: 'session_meta', payload: { source: { subagent: { other: 'guardian' } } }
  })}\n`);
  await invoke(hookPath, {
    hook_event_name: 'UserPromptSubmit', session_id: 'parent', transcript_path: parentTranscript,
    prompt: '레토 알림 개선해줘'
  }, 'running', {}, 'codex');
  const registryBefore = fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8');
  const stateBefore = fs.readFileSync(path.join(directory, 'state.json'), 'utf8');

  for (const event of ['PostToolUse', 'PermissionRequest', 'Stop', 'SessionEnd']) {
    await invoke(hookPath, {
      hook_event_name: event, session_id: 'parent', transcriptPath: guardianTranscript,
      tool_name: 'Bash', last_assistant_message: 'Guardian review complete'
    }, 'waving', {}, 'codex');
    assert.equal(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8'), registryBefore, event);
    assert.equal(fs.readFileSync(path.join(directory, 'state.json'), 'utf8'), stateBefore, event);
  }
});

test('keeps a user Codex session whose title mentions Guardian review', async () => {
  const directory = freshHook('retto-hook-codex-guardian-title-');
  const hookPath = path.join(directory, 'hook.cjs');
  const transcriptPath = path.join(directory, 'rollout-user.jsonl');
  fs.writeFileSync(transcriptPath, `${JSON.stringify({ type: 'session_meta', payload: { source: 'cli' } })}\n`);
  const codexHome = path.join(directory, 'codex-home');
  fs.mkdirSync(codexHome);
  fs.writeFileSync(path.join(codexHome, 'session_index.jsonl'), `${JSON.stringify({
    id: 'guardian-question', thread_name: 'Guardian review 알림을 개선해줘'
  })}\n`);

  await invoke(hookPath, {
    hook_event_name: 'UserPromptSubmit', session_id: 'guardian-question', transcript_path: transcriptPath,
    prompt: 'Guardian review 알림을 개선해줘'
  }, 'running', { CODEX_HOME: codexHome }, 'codex');
  await invoke(hookPath, {
    hook_event_name: 'Stop', session_id: 'guardian-question', transcript_path: transcriptPath
  }, 'waving', { CODEX_HOME: codexHome }, 'codex');

  const session = registry(directory)['codex:guardian-question'];
  assert.equal(session.sessionTitle, 'Guardian review 알림을 개선해줘');
  assert.equal(session.state, 'waving');
  assert.equal(session.attention, true);
});

test('keeps Codex hooks compatible when rollout metadata is missing or unreadable', async () => {
  const directory = freshHook('retto-hook-codex-metadata-compat-');
  const hookPath = path.join(directory, 'hook.cjs');
  const noMetadata = path.join(directory, 'rollout-without-metadata.jsonl');
  const invalidMetadata = path.join(directory, 'rollout-invalid-metadata.jsonl');
  fs.writeFileSync(noMetadata, `${JSON.stringify({ type: 'event_msg', payload: { type: 'task_started' } })}\n`);
  fs.writeFileSync(invalidMetadata, '{"type":"session_meta","payload":\n');
  for (const [sessionId, transcriptPath] of [
    ['no-path', undefined],
    ['missing-file', path.join(directory, 'missing.jsonl')],
    ['no-metadata', noMetadata],
    ['invalid-metadata', invalidMetadata],
    ['unreadable-file', directory]
  ]) {
    await invoke(hookPath, {
      hook_event_name: 'UserPromptSubmit', session_id: sessionId, transcript_path: transcriptPath,
      prompt: '일반 작업을 진행해줘'
    }, 'running', {}, 'codex');
    assert.equal(registry(directory)[`codex:${sessionId}`].state, 'running', sessionId);
  }
});

test('maps a failed Codex tool result to failed', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'retto-hook-codex-failure-'));
  const hookPath = path.join(directory, 'hook.cjs');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);
  await invoke(hookPath, {
    hook_event_name: 'PostToolUse',
    session_id: 'failed-tool',
    tool_name: 'Bash',
    tool_response: { exit_code: 2, output: 'nope' }
  }, 'running', {}, 'codex');
  const session = JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8')).sessions['codex:failed-tool'];
  assert.equal(session.state, 'failed');
  assert.equal(session.attention, true);
});

test('maps read tools to review and mutating tools to running', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'reto-hook-state-'));
  const hookPath = path.join(directory, 'hook.cjs');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);
  await invoke(hookPath, { hook_event_name: 'PreToolUse', session_id: 'read', tool_name: 'Read' });
  await invoke(hookPath, { hook_event_name: 'PreToolUse', session_id: 'write', tool_name: 'Edit' });
  const registry = JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8'));
  assert.equal(registry.sessions.read.state, 'review');
  assert.equal(registry.sessions.write.state, 'running');
});

/// 오버레이는 이 값으로 클릭했을 때 VS Code 를 띄울지 Claude 앱을 띄울지 정한다.
/// 훅이 환경변수를 잘못 읽으면 클릭이 통째로 엉뚱한 앱으로 간다.
test('records which client each session came from', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'reto-hook-client-'));
  const hookPath = path.join(directory, 'hook.cjs');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);

  const cases = [
    ['code', { CLAUDE_CODE_ENTRYPOINT: 'claude-vscode' }, 'vscode'],
    // 실측값. 앱 번들 코드만 읽고 sdk-ts 로 짐작했다가 실제 세션을 오분류했다.
    ['desktop', { CLAUDE_CODE_ENTRYPOINT: 'claude-desktop' }, 'claude'],
    ['sdk', { CLAUDE_CODE_ENTRYPOINT: 'sdk-ts' }, 'claude'],
    ['agent', { CLAUDE_CODE_ENTRYPOINT: 'local-agent' }, 'claude'],
    ['terminal', { CLAUDE_CODE_ENTRYPOINT: 'cli' }, 'cli'],
    // Orca 채팅. 예전에는 Claude 앱으로 분류되어 클릭하면 Claude 앱이 앞으로 왔다.
    ['orca-chat', { CLAUDE_CODE_ENTRYPOINT: 'orca' }, 'orca'],
    ['unknown', {}, ''],
    // EXECPATH 는 더 이상 보지 않는다. VS Code 바이너리로 데스크탑 앱이 돌아도 entrypoint 가 답이다.
    ['desktop-via-code-binary', {
      CLAUDE_CODE_ENTRYPOINT: 'claude-desktop',
      CLAUDE_CODE_EXECPATH: '/Users/x/.vscode/extensions/anthropic.claude-code/resources/native-binary/claude'
    }, 'claude']
  ];
  for (const [sessionId, env, expected] of cases) {
    await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: sessionId }, 'running', env);
    const registry = JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8'));
    assert.equal(registry.sessions[sessionId].client, expected, sessionId);
  }
});

/// 클라이언트를 못 읽은 훅 한 번이 이미 알아낸 값을 지우면, 그 세션 클릭이 그때부터 엉뚱한 앱으로 간다.
test('keeps a known client when a later hook cannot read the environment', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'reto-hook-client-keep-'));
  const hookPath = path.join(directory, 'hook.cjs');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);
  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 's' }, 'running', { CLAUDE_CODE_ENTRYPOINT: 'sdk-ts' });
  await invoke(hookPath, { hook_event_name: 'Stop', session_id: 's' }, 'waving', {});
  const registry = JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8'));
  assert.equal(registry.sessions.s.client, 'claude');
});

const DESKTOP = { CLAUDE_CODE_ENTRYPOINT: 'claude-desktop' };

function freshHook(prefix) {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), prefix));
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), path.join(directory, 'hook.cjs'));
  return directory;
}

function registry(directory) {
  return JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8')).sessions;
}

/// Claude 데스크탑 앱은 턴마다 프로세스를 새로 띄웠다 내려서 Stop 2초 뒤에 SessionStart 가 또 온다.
/// 그걸 그대로 받으면 jumping(20) 이 running(40)·waving(55) 을 덮어 세션이 목록 바닥으로 내려가고,
/// 레토가 그 세션을 아예 안 쳐다본다. 클로드 앱에서 "생각중" 이 안 뜨던 이유가 이것이다.
test('a restart on a live session does not overwrite what it was doing', async () => {
  const directory = freshHook('reto-hook-restart-');
  const hookPath = path.join(directory, 'hook.cjs');

  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 's', prompt: '해줘' }, 'running', DESKTOP);
  const working = registry(directory).s;
  await invoke(hookPath, { hook_event_name: 'SessionStart', session_id: 's', source: 'resume' }, 'idle', DESKTOP);
  const after = registry(directory).s;

  assert.equal(after.state, 'running');
  // 시각까지 그대로여야 한다. 밀면 이미 읽은 알림이 안 읽음으로 되살아난다.
  assert.equal(after.updatedAtMs, working.updatedAtMs);
});

test('a restart right after Stop keeps the completion notice', async () => {
  const directory = freshHook('reto-hook-restart-done-');
  const hookPath = path.join(directory, 'hook.cjs');

  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 's', prompt: '해줘' }, 'running', DESKTOP);
  await invoke(hookPath, { hook_event_name: 'Stop', session_id: 's' }, 'waving', DESKTOP);
  await invoke(hookPath, { hook_event_name: 'SessionStart', session_id: 's', source: 'resume' }, 'idle', DESKTOP);

  const after = registry(directory).s;
  assert.equal(after.state, 'waving');
  assert.equal(after.attention, true);
});

test('ending right after Stop keeps the completion notice until it is seen', async () => {
  const directory = freshHook('retto-hook-end-done-');
  const hookPath = path.join(directory, 'hook.cjs');

  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 's', prompt: '해줘' }, 'running', DESKTOP);
  await invoke(hookPath, { hook_event_name: 'Stop', session_id: 's' }, 'waving', DESKTOP);
  const completed = registry(directory).s;
  await invoke(hookPath, { hook_event_name: 'SessionEnd', session_id: 's' }, 'idle', DESKTOP);

  const after = registry(directory).s;
  assert.equal(after.state, 'waving');
  assert.equal(after.attention, true);
  assert.equal(after.closed, false);
  assert.equal(after.updatedAtMs, completed.updatedAtMs);
});

/// Orca 채팅은 Stop 1~5초 뒤 내부 하위 에이전트의 SubagentStop 을 보낸다. 완료가 작업 중으로 바뀌면 안 된다.
test('a subagent hook after Stop keeps the completion notice', async () => {
  const directory = freshHook('retto-hook-subagent-after-stop-');
  const hookPath = path.join(directory, 'hook.cjs');
  const orca = { CLAUDE_CODE_ENTRYPOINT: 'orca', ORCA_AGENT_SESSION_ID: '6a2b3c2a-ebaf-42bd-8acf-1f537b9f9970' };

  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 's', prompt: '해줘' }, 'running', orca);
  await invoke(hookPath, { hook_event_name: 'Stop', session_id: 's' }, 'waving', orca);
  const completed = registry(directory).s;
  await invoke(hookPath, { hook_event_name: 'SubagentStop', session_id: 's' }, 'running', orca);
  await invoke(hookPath, { hook_event_name: 'SubagentStart', session_id: 's' }, 'running', orca);

  const after = registry(directory).s;
  assert.equal(after.state, 'waving');
  assert.equal(after.attention, true);
  assert.equal(after.updatedAtMs, completed.updatedAtMs);
});

test('a subagent inside a turn still reads as working', async () => {
  const directory = freshHook('retto-hook-subagent-in-turn-');
  const hookPath = path.join(directory, 'hook.cjs');

  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 's', prompt: '해줘' }, 'running', DESKTOP);
  await invoke(hookPath, { hook_event_name: 'SubagentStart', session_id: 's' }, 'running', DESKTOP);
  assert.equal(registry(directory).s.state, 'running');
  await invoke(hookPath, { hook_event_name: 'SubagentStop', session_id: 's' }, 'running', DESKTOP);
  assert.equal(registry(directory).s.state, 'running');
});

test('ending after a failure or input request keeps the attention state', async () => {
  for (const [event, fallback, expected] of [
    ['StopFailure', 'failed', 'failed'],
    ['PermissionRequest', 'waiting', 'waiting']
  ]) {
    const directory = freshHook(`retto-hook-end-${expected}-`);
    const hookPath = path.join(directory, 'hook.cjs');

    await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 's', prompt: '해줘' }, 'running', DESKTOP);
    await invoke(hookPath, { hook_event_name: event, session_id: 's' }, fallback, DESKTOP);
    const attention = registry(directory).s;
    await invoke(hookPath, { hook_event_name: 'SessionEnd', session_id: 's' }, 'idle', DESKTOP);

    const after = registry(directory).s;
    assert.equal(after.state, expected);
    assert.equal(after.attention, true);
    assert.equal(after.closed, false);
    assert.equal(after.updatedAtMs, attention.updatedAtMs);
  }
});

/// 오래 쉰 세션을 진짜로 되살린 것은 반겨야 한다. 유예를 통째로 무시하면 그게 사라진다.
test('a restart on a long-quiet session still greets', async () => {
  const directory = freshHook('reto-hook-restart-old-');
  const hookPath = path.join(directory, 'hook.cjs');

  await invoke(hookPath, { hook_event_name: 'Stop', session_id: 's' }, 'waving', DESKTOP);
  const registryPath = path.join(directory, 'sessions.json');
  const stored = JSON.parse(fs.readFileSync(registryPath, 'utf8'));
  const longAgo = Date.now() - 3 * 60 * 60 * 1000;
  stored.sessions.s.updatedAtMs = longAgo;
  fs.writeFileSync(registryPath, JSON.stringify(stored));

  await invoke(hookPath, { hook_event_name: 'SessionStart', session_id: 's', source: 'resume' }, 'idle', DESKTOP);
  const after = registry(directory).s;
  assert.equal(after.state, 'jumping');
  assert.ok(after.updatedAtMs > longAgo);
});

/// 클로드 앱은 창을 띄우거나 폴더를 훑을 때마다 프롬프트 한 번 없는 세션을 1초짜리로 만들었다 버린다.
/// 실측에서 한 번에 세 개씩 났다. 껍데기로 남으면 레지스트리가 하루치 쓰레기로 찬다.
test('a session that ended without anyone saying anything leaves no record', async () => {
  const directory = freshHook('reto-hook-ghost-');
  const hookPath = path.join(directory, 'hook.cjs');

  await invoke(hookPath, { hook_event_name: 'SessionStart', session_id: 'ghost', cwd: '/tmp/x' }, 'idle', DESKTOP);
  assert.ok(registry(directory).ghost, '살아 있는 동안에는 있어야 한다');
  await invoke(hookPath, { hook_event_name: 'SessionEnd', session_id: 'ghost', cwd: '/tmp/x' }, 'idle', DESKTOP);
  assert.equal(registry(directory).ghost, undefined);
});

test('a session someone actually used survives its end', async () => {
  const directory = freshHook('reto-hook-real-end-');
  const hookPath = path.join(directory, 'hook.cjs');

  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 'real', prompt: '해줘' }, 'running', DESKTOP);
  await invoke(hookPath, { hook_event_name: 'SessionEnd', session_id: 'real' }, 'idle', DESKTOP);
  const after = registry(directory).real;
  assert.equal(after.closed, true);
  assert.ok(after.promptedAt);
});

/// 이미 쌓인 껍데기도 다음 훅이 돌 때 함께 쓸어낸다.
test('ghosts already in the file get swept on the next write', async () => {
  const directory = freshHook('reto-hook-sweep-');
  const hookPath = path.join(directory, 'hook.cjs');
  fs.writeFileSync(path.join(directory, 'sessions.json'), JSON.stringify({
    version: 1,
    sessions: {
      husk: { sessionId: 'husk', state: 'idle', closed: true, updatedAtMs: Date.now() },
      kept: { sessionId: 'kept', state: 'idle', closed: true, updatedAtMs: Date.now(), sessionTitle: '백오피스' }
    }
  }));

  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 'new', prompt: '해줘' }, 'running', DESKTOP);
  const after = registry(directory);
  assert.equal(after.husk, undefined);
  assert.ok(after.kept);
});

/// 훅은 두 클라이언트의 트랜스크립트를 함께 읽는다. Codex 롤아웃은 한 겹 더 싸여 있고
/// 글 조각의 이름도 `output_text` 라, Claude 모양만 보던 파서는 말풍선을 빈 채로 남겼다.
test('reads the latest line from both Claude and Codex transcripts', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'retto-hook-transcript-'));
  const hookPath = path.join(directory, 'hook.cjs');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);

  const claudeTranscript = path.join(directory, 'claude.jsonl');
  fs.writeFileSync(claudeTranscript, [
    JSON.stringify({ type: 'ai-title', aiTitle: '레토 훅 고치기' }),
    JSON.stringify({ type: 'assistant', message: { content: [{ type: 'text', text: '옛 문장' }] } }),
    JSON.stringify({ type: 'assistant', message: { content: [{ type: 'text', text: '클로드가 하는 말' }] } })
  ].join('\n') + '\n');

  const codexTranscript = path.join(directory, 'rollout.jsonl');
  fs.writeFileSync(codexTranscript, [
    JSON.stringify({ type: 'session_meta', payload: { cwd: '/tmp/codex-project' } }),
    JSON.stringify({ type: 'event_msg', payload: { type: 'agent_message', message: '[external_agent_tool_result] 도구 결과' } }),
    JSON.stringify({
      type: 'response_item',
      payload: { type: 'message', role: 'assistant', content: [{ type: 'output_text', text: '코덱스가 하는 말' }] }
    })
  ].join('\n') + '\n');

  await invoke(hookPath, {
    hook_event_name: 'Stop',
    session_id: 'claude-transcript',
    transcript_path: claudeTranscript
  }, 'waving');
  await invoke(hookPath, {
    hook_event_name: 'Stop',
    session_id: 'codex-transcript',
    transcript_path: codexTranscript
  }, 'waving', {}, 'codex');

  const sessions = JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8')).sessions;
  assert.equal(sessions['claude-transcript'].lastAssistantMessage, '클로드가 하는 말');
  assert.equal(sessions['claude-transcript'].sessionTitle, '레토 훅 고치기');
  assert.equal(sessions['codex:codex-transcript'].lastAssistantMessage, '코덱스가 하는 말');
});

/// Codex 롤아웃에는 이름 줄이 없다. 이름은 `session_index.jsonl` 에 따로 적히므로
/// 그걸 안 읽으면 이름표가 프로젝트 이름이나 첫 프롬프트로 떨어진다.
test('names a Codex session from the thread index', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'retto-hook-thread-name-'));
  const hookPath = path.join(directory, 'hook.cjs');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);

  const codexHome = path.join(directory, 'codex-home');
  fs.mkdirSync(codexHome);
  fs.writeFileSync(path.join(codexHome, 'session_index.jsonl'), [
    JSON.stringify({ id: 'other-thread', thread_name: '남의 스레드' }),
    JSON.stringify({ id: 'thread-named', thread_name: '옛 이름' }),
    JSON.stringify({ id: 'thread-named', thread_name: '레토 펫 코덱스 지원' })
  ].join('\n') + '\n');

  await invoke(hookPath, {
    hook_event_name: 'UserPromptSubmit',
    session_id: 'thread-named',
    cwd: '/tmp/codex-project',
    prompt: '코덱스도 같이 쓸 수 있게 해줘'
  }, 'running', { CODEX_HOME: codexHome }, 'codex');
  await invoke(hookPath, {
    hook_event_name: 'UserPromptSubmit',
    session_id: 'thread-unnamed',
    cwd: '/tmp/codex-project',
    prompt: '이름 없는 스레드'
  }, 'running', { CODEX_HOME: codexHome }, 'codex');

  const sessions = JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8')).sessions;
  assert.equal(sessions['codex:thread-named'].sessionTitle, '레토 펫 코덱스 지원');
  assert.equal(sessions['codex:thread-unnamed'].sessionTitle, '');
  assert.equal(sessions['codex:thread-unnamed'].displayTitle, '이름 없는 스레드');
});

test('the shim finds node even when the path chosen at install time is gone', { skip: process.platform === 'win32' && 'hook.sh 는 Windows 에서 쓰지 않는다' }, async () => {
  // settings.json 에 node 절대경로를 직접 넣던 시절에는, nvm 으로 버전을 바꿔
  // 그 경로가 사라지면 훅 전체가 동작을 멈췄다. hook.sh 는 다른 자리를 마저 찾아본다.
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'retto-shim-'));
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), path.join(directory, 'hook.cjs'));
  const shimPath = path.join(directory, 'hook.sh');
  const template = fs.readFileSync(path.join(__dirname, '..', 'hook.sh'), 'utf8');
  fs.writeFileSync(shimPath, template.replace('__RETTO_NODE__', '/nope/node/v1/bin/node'), { mode: 0o755 });

  await new Promise((resolve, reject) => {
    const child = spawn(shimPath, ['running'], { stdio: ['pipe', 'ignore', 'pipe'] });
    let stderr = '';
    child.stderr.on('data', (chunk) => { stderr += chunk; });
    child.on('error', reject);
    child.on('exit', (code) => code === 0 ? resolve() : reject(new Error(stderr || `exit ${code}`)));
    child.stdin.end(JSON.stringify({
      hook_event_name: 'UserPromptSubmit',
      session_id: 'shim-session',
      cwd: '/tmp/shim-project',
      prompt: '실행기로 들어온 작업'
    }));
  });

  const registry = JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8'));
  assert.equal(registry.sessions['shim-session'].state, 'running');
  assert.equal(registry.sessions['shim-session'].displayTitle, '실행기로 들어온 작업');
});

test('the shim ends without an error when no node exists at all', { skip: process.platform === 'win32' && 'hook.sh 는 Windows 에서 쓰지 않는다' }, async () => {
  // 훅이 실패하면 Claude Code 가 경고를 띄운다. node 가 없는 사람 화면에
  // 레토 때문에 경고가 붙는 것은 과하다.
  //
  // 이 기계에는 node 가 있으므로, 후보 자리를 전부 없는 경로로 바꿔 그 상황을 만든다.
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'retto-shim-none-'));
  const shimPath = path.join(directory, 'hook.sh');
  const template = fs.readFileSync(path.join(__dirname, '..', 'hook.sh'), 'utf8')
    .replace('__RETTO_NODE__', '/nope/pinned')
    .replaceAll('/opt/homebrew/bin/node', '/nope/homebrew')
    .replaceAll('/usr/local/bin/node', '/nope/local')
    .replaceAll('/usr/bin/node', '/nope/usr');
  fs.writeFileSync(shimPath, template, { mode: 0o755 });

  const code = await new Promise((resolve, reject) => {
    // PATH 와 HOME 도 비워 command -v 와 버전 관리자 자리까지 없앤다.
    const child = spawn('/bin/sh', [shimPath, 'running'], {
      stdio: ['pipe', 'ignore', 'ignore'],
      env: { PATH: '/nonexistent', HOME: path.join(directory, 'no-home') }
    });
    child.on('error', reject);
    child.on('exit', resolve);
    child.stdin.end('{}');
  });
  assert.equal(code, 0);
  // 아무것도 하지 않고 끝났다는 증거. node 가 돌았다면 여기 기록이 생긴다.
  assert.equal(fs.existsSync(path.join(directory, 'sessions.json')), false);
});

test('names a session by its first request, not by the replies that follow', async () => {
  // 세션명이 아직 없을 때 쓰는 대타가 displayTitle 이다. 예전에는 프롬프트가 올 때마다
  // 덮어써서, 이름표 자리에 방금 친 답("B"·"ㅇㅇ 해결햇어?")이 떴다. 길이로는 못 거른다.
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'reto-hook-'));
  const hookPath = path.join(directory, 'hook.cjs');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);
  const send = (session_id, prompt) => invoke(hookPath, {
    hook_event_name: 'UserPromptSubmit', session_id, prompt, cwd: '/tmp/planning'
  }, 'running');

  await send('first', '세션명 오류를 고쳐줘');
  await send('first', 'B');
  await send('first', 'ㅇㅇ 해결햇어?');
  // 첫 입력이 답이면 이름을 정하지 않는다 — 훅이 대화 도중에 붙은 세션이 그렇다.
  await send('joined', '재진행');
  await send('joined', '이제 진짜 긴 요청이다');

  const registry = JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8'));
  assert.equal(registry.sessions.first.displayTitle, '세션명 오류를 고쳐줘');
  assert.equal(registry.sessions.joined.displayTitle, '');
});

// Windows 의 Claude Code 는 훅을 버전에 따라 Git Bash 나 PowerShell 로 돌린다는 보고가 있다.
// 그래서 Windows 용 한 줄을 이 기계에 있는 셸마다 실제로 돌려 상태가 적히는지 본다.
// 맥에서는 sh 하나, Windows CI 에서는 cmd · PowerShell · bash 셋을 본다.
function shellsHere() {
  if (process.platform !== 'win32') return [['sh', '/bin/sh', ['-c']]];
  const shells = [
    ['cmd', 'cmd.exe', ['/d', '/s', '/c']],
    ['PowerShell', 'powershell.exe', ['-NoProfile', '-NonInteractive', '-Command']]
  ];
  const gitBash = 'C:/Program Files/Git/bin/bash.exe';
  if (fs.existsSync(gitBash)) shells.push(['Git Bash', gitBash, ['-c']]);
  return shells;
}

for (const [label, shell, flags] of shellsHere()) {
  test(`the Windows-form hook line records state when run by ${label}`, async () => {
    const { hookCommand } = require('../lib/hook-settings');
    const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'retto 셸 '));
    const hookPath = path.join(directory, 'hook.cjs');
    fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);
    const nodeDir = path.dirname(process.execPath);
    const command = hookCommand(hookPath, ['running'], 'win32');
    await new Promise((resolve, reject) => {
      const child = spawn(shell, [...flags, command], {
        stdio: ['pipe', 'ignore', 'pipe'],
        windowsVerbatimArguments: label === 'cmd',
        env: { ...process.env, PATH: `${nodeDir}${path.delimiter}${process.env.PATH || ''}`, CLAUDE_CODE_ENTRYPOINT: '' }
      });
      let stderr = '';
      child.stderr.on('data', (chunk) => { stderr += chunk; });
      child.on('error', reject);
      child.on('exit', (code) => code === 0 ? resolve() : reject(new Error(stderr || `exit ${code}`)));
      child.stdin.end(JSON.stringify({ session_id: 'shell-check', hook_event_name: 'UserPromptSubmit', prompt: '셸 확인용 요청', cwd: directory }));
    });
    const registry = JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8'));
    const record = Object.values(registry.sessions || registry).find((item) => item && item.rawSessionId === 'shell-check' || item?.sessionId === 'shell-check');
    assert.ok(record, `${label}: sessions.json 에 세션이 없다`);
    assert.equal(record.state, 'running');
  });
}

test('late approval and progress hooks cannot reopen a completed tool or turn', async () => {
  const directory = freshHook('retto-hook-order-');
  const hook = path.join(directory, 'hook.cjs');
  const base = { session_id: 'ordered', turn_id: 'turn-a', tool_use_id: 'tool-a' };
  await invoke(hook, { ...base, hook_event_name: 'UserPromptSubmit' }, 'running', {}, 'codex');
  await invoke(hook, { ...base, hook_event_name: 'PostToolUse' }, 'running', {}, 'codex');
  await invoke(hook, { ...base, hook_event_name: 'PermissionRequest' }, 'waiting', {}, 'codex');
  assert.equal(registry(directory)['codex:ordered'].state, 'running');
  await invoke(hook, { ...base, hook_event_name: 'Stop' }, 'waving', {}, 'codex');
  await invoke(hook, { ...base, tool_use_id: 'other', hook_event_name: 'PreToolUse' }, 'running', {}, 'codex');
  assert.equal(registry(directory)['codex:ordered'].state, 'waving');
  await invoke(hook, { ...base, turn_id: 'turn-b', hook_event_name: 'UserPromptSubmit' }, 'running', {}, 'codex');
  await invoke(hook, { ...base, hook_event_name: 'PermissionRequest' }, 'waiting', {}, 'codex');
  assert.equal(registry(directory)['codex:ordered'].state, 'running');
});

test('parallel tool progress preserves pending approvals until their own result arrives', async () => {
  const directory = freshHook('retto-hook-parallel-approval-');
  const hook = path.join(directory, 'hook.cjs');
  const base = { session_id: 'parallel', turn_id: 'turn-a' };
  for (const id of ['a', 'b']) {
    await invoke(hook, { ...base, tool_use_id: id, hook_event_name: 'PermissionRequest' }, 'waiting', {}, 'codex');
  }
  await invoke(hook, { ...base, tool_use_id: 'other', hook_event_name: 'PostToolUse' }, 'running', {}, 'codex');
  assert.equal(registry(directory)['codex:parallel'].state, 'waiting');
  await invoke(hook, { ...base, tool_use_id: 'a', hook_event_name: 'PostToolUse' }, 'running', {}, 'codex');
  assert.equal(registry(directory)['codex:parallel'].state, 'waiting');
  await invoke(hook, { ...base, tool_use_id: 'b', hook_event_name: 'PostToolUse' }, 'running', {}, 'codex');
  assert.equal(registry(directory)['codex:parallel'].state, 'running');
});

test('rollout evidence rejects a late permission even after registry restart', async () => {
  const directory = freshHook('retto-hook-rollout-order-');
  const hook = path.join(directory, 'hook.cjs');
  const transcript = path.join(directory, 'rollout.jsonl');
  fs.writeFileSync(transcript, [
    { type: 'event_msg', payload: { type: 'task_started', turn_id: 'new-turn' } },
    { type: 'response_item', payload: { type: 'custom_tool_call_output', call_id: 'finished-tool', output: 'done' } }
  ].map(JSON.stringify).join('\n'));
  const base = { session_id: 'rollout-order', transcript_path: transcript, hook_event_name: 'PermissionRequest' };
  await invoke(hook, { ...base, turn_id: 'old-turn', tool_use_id: 'old-tool' }, 'waiting', {}, 'codex');
  assert.equal(fs.existsSync(path.join(directory, 'sessions.json')), false);
  await invoke(hook, { ...base, turn_id: 'new-turn', tool_use_id: 'finished-tool' }, 'waiting', {}, 'codex');
  assert.equal(fs.existsSync(path.join(directory, 'sessions.json')), false);
});

test('denied or failed approval is removed and cannot be reopened by a delayed hook', async () => {
  for (const event of ['PermissionDenied', 'PostToolUseFailure']) {
    const directory = freshHook('retto-hook-denied-');
    const hook = path.join(directory, 'hook.cjs');
    const base = { session_id: 'denied', turn_id: 'turn-a', tool_use_id: 'tool-a' };
    await invoke(hook, { ...base, hook_event_name: 'PermissionRequest' }, 'waiting', {}, 'codex');
    await invoke(hook, { ...base, hook_event_name: event }, 'failed', {}, 'codex');
    assert.equal(registry(directory)['codex:denied'].state, 'failed');
    await invoke(hook, { ...base, hook_event_name: 'PermissionRequest' }, 'waiting', {}, 'codex');
    assert.equal(registry(directory)['codex:denied'].state, 'failed');
  }
});

test('a late UserPromptSubmit cannot clear approval already requested in the same turn', async () => {
  const directory = freshHook('retto-hook-late-prompt-');
  const hook = path.join(directory, 'hook.cjs');
  const base = { session_id: 'prompt', turn_id: 'turn-a' };
  await invoke(hook, { ...base, tool_use_id: 'tool-a', hook_event_name: 'PermissionRequest' }, 'waiting', {}, 'codex');
  await invoke(hook, { ...base, hook_event_name: 'UserPromptSubmit' }, 'running', {}, 'codex');
  assert.equal(registry(directory)['codex:prompt'].state, 'waiting');
});

test('new prompt may arrive before task_started is flushed, without accepting an old prompt later', async () => {
  const directory = freshHook('retto-hook-prompt-flush-');
  const hook = path.join(directory, 'hook.cjs');
  const transcript = path.join(directory, 'rollout.jsonl');
  fs.writeFileSync(transcript, JSON.stringify({ type: 'event_msg', payload: { type: 'task_started', turn_id: 'old-turn' } }));
  const base = { session_id: 'flush', transcript_path: transcript, hook_event_name: 'UserPromptSubmit' };
  await invoke(hook, { ...base, turn_id: 'new-turn' }, 'running', {}, 'codex');
  assert.equal(registry(directory)['codex:flush'].turnId, 'new-turn');
  await invoke(hook, { ...base, turn_id: 'new-turn', tool_use_id: 'new-tool', hook_event_name: 'PermissionRequest' }, 'waiting', {}, 'codex');
  assert.equal(registry(directory)['codex:flush'].state, 'waiting');
  await invoke(hook, { ...base, turn_id: 'old-turn' }, 'running', {}, 'codex');
  assert.equal(registry(directory)['codex:flush'].turnId, 'new-turn');
  assert.equal(registry(directory)['codex:flush'].state, 'waiting');
});

test('legacy prompt without turn ID does not retire the current active turn', async () => {
  const directory = freshHook('retto-hook-legacy-turn-');
  const hook = path.join(directory, 'hook.cjs');
  const transcript = path.join(directory, 'rollout.jsonl');
  fs.writeFileSync(transcript, JSON.stringify({ type: 'event_msg', payload: { type: 'task_started', turn_id: 'current-turn' } }));
  const base = { session_id: 'legacy-turn', transcript_path: transcript };
  await invoke(hook, { ...base, hook_event_name: 'UserPromptSubmit' }, 'running', {}, 'codex');
  await invoke(hook, { ...base, turn_id: 'current-turn', tool_use_id: 'tool-a', hook_event_name: 'PermissionRequest' }, 'waiting', {}, 'codex');
  assert.equal(registry(directory)['codex:legacy-turn'].state, 'waiting');
});

/// 클릭했을 때 Orca 의 그 탭을 고르려면 Orca 가 넘긴 식별자가 남아 있어야 한다.
/// Orca 터미널에서 띄운 다른 앱이 변수를 물려받아도 그 세션을 Orca 것으로 보지 않는다.
test('records Orca chat and terminal identifiers only for Orca-launched sessions', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'reto-hook-orca-'));
  const hookPath = path.join(directory, 'hook.cjs');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);
  const orcaEnv = { ORCA_AGENT_SESSION_ID: 'claude_5ff065f5_07c7', ORCA_TERMINAL_HANDLE: '' };
  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 'chat' }, 'running',
    { CLAUDE_CODE_ENTRYPOINT: 'orca', ...orcaEnv });
  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 'term' }, 'running',
    { CLAUDE_CODE_ENTRYPOINT: 'cli', ORCA_TERMINAL_HANDLE: 'term_abc123' });
  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 'code' }, 'running',
    { CLAUDE_CODE_ENTRYPOINT: 'claude-vscode', ...orcaEnv });
  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 'thread-orca' }, 'running',
    { ORCA_AGENT_SESSION_ID: 'codex_9908c202' }, 'codex');
  // 모양이 다른 값은 잘라 쓰지 않고 버린다. 잘린 ID 는 다른 탭을 가리킨다.
  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 'bad' }, 'running',
    { CLAUDE_CODE_ENTRYPOINT: 'orca', ORCA_AGENT_SESSION_ID: 'bad id; rm -rf' });
  // 식별자를 못 읽은 다음 훅이 이미 알아낸 값을 지우지 않는다.
  await invoke(hookPath, { hook_event_name: 'Stop', session_id: 'chat' }, 'waving', { CLAUDE_CODE_ENTRYPOINT: 'orca' });

  const { sessions } = JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8'));
  assert.equal(sessions.chat.client, 'orca');
  assert.equal(sessions.chat.orcaSessionId, 'claude_5ff065f5_07c7');
  assert.equal(sessions.term.client, 'cli');
  assert.equal(sessions.term.orcaTerminalHandle, 'term_abc123');
  assert.equal(sessions.term.orcaSessionId, '');
  assert.equal(sessions.code.client, 'vscode');
  assert.equal(sessions.code.orcaSessionId, '');
  assert.equal(sessions['codex:thread-orca'].client, 'codex');
  assert.equal(sessions['codex:thread-orca'].orcaSessionId, 'codex_9908c202');
  assert.equal(sessions.bad.orcaSessionId, '');
});

test('records Retto chat conversations but not the ones its self-tests start', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'retto-hook-assistant-'));
  const hookPath = path.join(directory, 'hook.cjs');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);
  const root = path.join(os.homedir(), 'Library', 'Application Support', 'Retto', 'assistant');
  const send = (session_id, cwd) => invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id, cwd, prompt: '레토 창에서 보낸 말' }, 'running', { RETTO_ASSISTANT: '1' });
  await send('probe', path.join(os.tmpdir(), 'retto-assistant-probe', 'home'));
  await send('lookalike', `${root}-other`);
  await send('unknown', undefined);
  assert.equal(fs.existsSync(path.join(directory, 'sessions.json')), false);
  await send('chat', path.join(root, 'home'));
  await send('worktree', path.join(root, 'worktrees', 'a1', 'repo'));
  const registry = JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8'));
  assert.deepEqual(Object.keys(registry.sessions).sort(), ['chat', 'worktree']);
});

test('counts only running background tasks and keeps the count through later subagent news', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'retto-hook-background-'));
  const hookPath = path.join(directory, 'hook.cjs');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);
  const send = (event, extra) => invoke(hookPath, { hook_event_name: event, session_id: 's', prompt: '설치해 줘', ...extra }, 'running');
  const count = () => JSON.parse(fs.readFileSync(path.join(directory, 'sessions.json'), 'utf8')).sessions.s;
  await send('UserPromptSubmit');
  await send('Stop', { background_tasks: [{ id: 'a', status: 'running' }, { id: 'b' }, { id: 'c', status: 'completed' }] });
  assert.equal(count().state, 'waving');
  assert.equal(count().backgroundTaskCount, 2);
  await send('SubagentStop');
  assert.equal(count().backgroundTaskCount, 2);
  await send('SubagentStop', { background_tasks: [] });
  assert.equal(count().state, 'waving');
  assert.equal(count().backgroundTaskCount, 0);
  await send('Stop', { background_tasks: [{ id: 'a', status: 'running' }] });
  await send('SessionEnd');
  assert.equal(count().backgroundTaskCount, 0);
});

// 끝난 도구 목록은 늦게 온 소식을 거르는 데만 씀. 조용한 세션 것까지 다 들고 있으면 앱이 자주 읽는 파일이 커짐.
test('keeps only the latest finished tools for sessions that have been quiet for an hour', async () => {
  const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'retto-hook-finished-'));
  const hookPath = path.join(directory, 'hook.cjs');
  const registryPath = path.join(directory, 'sessions.json');
  fs.copyFileSync(path.join(__dirname, '..', 'hook.cjs'), hookPath);
  const read = () => JSON.parse(fs.readFileSync(registryPath, 'utf8'));
  const tools = Array.from({ length: 40 }, (_, index) => `tool-${index}`);
  for (const id of ['quiet', 'busy']) await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: id, prompt: '긴 작업을 부탁해' }, 'running');
  const registry = read();
  for (const id of ['quiet', 'busy']) registry.sessions[id].completedToolUseIds = [...tools];
  registry.sessions.quiet.updatedAtMs -= 2 * 60 * 60 * 1000;
  registry.sessions.quiet.receivedAtMs -= 2 * 60 * 60 * 1000;
  fs.writeFileSync(registryPath, JSON.stringify(registry));
  await invoke(hookPath, { hook_event_name: 'UserPromptSubmit', session_id: 'other', prompt: '다른 작업을 부탁해' }, 'running');
  assert.deepEqual(read().sessions.quiet.completedToolUseIds, tools.slice(-16));
  assert.equal(read().sessions.busy.completedToolUseIds.length, 40);
  // 방금 끝난 도구의 늦은 승인 요청은 한참 뒤에 와도 입력 대기로 바꾸지 않음.
  await invoke(hookPath, { hook_event_name: 'PermissionRequest', session_id: 'quiet', tool_use_id: 'tool-39', tool_name: 'Bash' }, 'waiting');
  assert.equal(read().sessions.quiet.state, 'running');
});
