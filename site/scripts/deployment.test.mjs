import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, existsSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const site = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const repo = path.dirname(site);

test('source changes to the docs, hosted installers or relay trigger site deployment', () => {
  const workflow = readFileSync(path.join(repo, '.github/workflows/docs-deploy.yml'), 'utf8');
  const expected = ['site/**', 'docs/**', 'src/secret-relay.ts', 'src/secret-shapes.ts',
    'src/pairing-code-relay.ts', 'package.json', 'package-lock.json'];
  for (const event of ['push', 'pull_request']) {
    const block = workflow.match(new RegExp('^  ' + event + ':\\n([\\s\\S]*?)(?=^  (?:push|pull_request|workflow_dispatch):|^permissions:)', 'm'))?.[1];
    assert.ok(block, event + ' trigger missing');
    assert.match(block, /branches: \[main\]/);
    assert.deepEqual([...block.matchAll(/^      - "([^"]+)"$/gm)].map(m => m[1]), expected);
  }
  for (const name of ['install.sh', 'setup.sh']) {
    assert.equal(existsSync(path.join(site, 'public', name)), true);
  }
  assert.match(workflow, /secrets\.VERCEL_TOKEN/);
  assert.match(workflow, /vars\.VERCEL_ORG_ID/);
  assert.match(workflow, /vars\.VERCEL_PROJECT_ID/);
  assert.match(workflow, /vercel@latest deploy --prod --yes --non-interactive/);
});

test('Git auto-deployments disabled while the serverless function and headers survive', () => {
  const config = JSON.parse(readFileSync(path.join(site, 'vercel.json'), 'utf8'));
  assert.equal(config.git.deploymentEnabled, false);
  assert.equal(Object.hasOwn(config, 'ignoreCommand'), false);
  assert.equal(config.functions['api/secrets.ts'].maxDuration, 15);
  assert.ok(config.headers.some(({ source }) => source === '/(.*)'));
});
