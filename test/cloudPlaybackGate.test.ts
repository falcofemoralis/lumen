import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { runInNewContext } from 'node:vm';

import ts from 'typescript';

function gate() {
  const text = readFileSync('src/context/CloudSyncContext.tsx', 'utf8');
  const source = ts.createSourceFile('CloudSync.tsx', text, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);
  let sync = '', listener = '';
  const visit = (node: ts.Node) => {
    if (ts.isVariableDeclaration(node) && node.name.getText(source) === 'syncNow') {
      sync = node.initializer!.getText(source);
    }
    if (ts.isCallExpression(node) && node.expression.getText(source) === 'navigationRef.addListener') {
      listener = node.arguments[1].getText(source);
    }
    ts.forEachChild(node, visit);
  };
  visit(source);
  let route = 'Player', scheduled = 0, started = 0;
  const context: any = {
    useCallback: (fn: Function) => fn, connected: true, isInternetAvailable: true,
    syncInProgressRef: { current: false }, pendingSyncRef: { current: false },
    PLAYER_SCREEN: 'Player', navigationRef: { getCurrentRoute: () => ({ name: route }) },
    scheduleSync: () => scheduled++, setSyncing: () => started++,
  };
  const compiled = ts.transpileModule(`globalThis.sync = ${ sync }; globalThis.listener = ${ listener };`,
    { compilerOptions: { target: ts.ScriptTarget.ES2022 } }).outputText;
  runInNewContext(compiled, context);

  return { context, route: (value: string) => { route = value; }, scheduled: () => scheduled, started: () => started };
}

test('automatic Drive synchronization waits while the player is visible', async () => {
  const player = gate(); await player.context.sync();
  assert.equal(player.context.pendingSyncRef.current, true);
  assert.equal(player.started(), 0);
  player.context.listener(); assert.equal(player.scheduled(), 0);
  player.route('Home'); player.context.listener(); assert.equal(player.scheduled(), 1);
});

test('a connected idle device checks Drive periodically and on resume', () => {
  const text = readFileSync('src/context/CloudSyncContext.tsx', 'utf8');
  const source = ts.createSourceFile('CloudSync.tsx', text, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);
  const effect = source.statements.flatMap(node => ts.isVariableStatement(node) ? [...node.declarationList.declarations] : [])
    .find(node => node.name.getText(source) === 'CloudSyncProvider')?.initializer;
  assert.ok(effect && ts.isArrowFunction(effect) && ts.isBlock(effect.body));
  const poll = effect.body.statements.find(node => node.getText(source).includes('setInterval(checkRemote'));
  assert.ok(poll);
  let tick = () => {}, resume = (_state: string) => {}, cleanup = () => {};
  let calls = 0, cleared = false;
  const ref = { currentState: 'active', addEventListener: (_event: string, cb: typeof resume) => {
    resume = cb;
    return { remove() {} };
  } };
  runInNewContext(ts.transpileModule(poll.getText(source), { compilerOptions: { target: ts.ScriptTarget.ES2022 } }).outputText, {
    authChecked: true, connected: true, isInternetAvailable: true, AppState: ref,
    REMOTE_SYNC_INTERVAL_MS: 30000, syncNowRef: { current: () => calls++ },
    useEffect: (fn: () => () => void) => { cleanup = fn(); },
    setInterval: (fn: typeof tick) => { tick = fn; return 1; },
    clearInterval: () => { cleared = true; },
  });
  tick();
  ref.currentState = 'background';
  tick();
  ref.currentState = 'active';
  resume('active');
  assert.equal(calls, 2);
  cleanup();
  assert.equal(cleared, true);
});
