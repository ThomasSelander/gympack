import { readFileSync, globSync } from 'node:fs';
import { Linter } from 'eslint';
import js from '@eslint/js';
import globals from 'globals';

const linter = new Linter();
function check(file, code, env, sourceType = 'module', offset = 0) {
  const errors = linter.verify(code, {
    languageOptions: { globals: env, sourceType },
    rules: {
      ...js.configs.recommended.rules,
      'no-empty': ['error', { allowEmptyCatch: true }],
    },
  });
  for (const e of errors) {
    console.error(`${file}:${offset + e.line}:${e.column} ${e.message} (${e.ruleId})`);
    process.exitCode = 1;
  }
}

const read = file => readFileSync(file, 'utf8');
for (const file of globSync(['scripts/*.js', 'tests/**/*.js', 'playwright.config.js'])) {
  check(file, read(file), globals.node);
}
check('scoring.js', read('scoring.js'), {});
check('highlights.js', read('highlights.js'), {});
check('backend.js', read('backend.js'), { ...globals.browser, BRapp: 'readonly' }, 'script');
check('config.js', read('config.js'), globals.browser, 'script');
check('sw.js', read('sw.js'), globals.serviceworker, 'script');

// Keep diagnostics aligned with the inline script in the deployed HTML.
for (const name of ['calendar.js','club.js','rivals.js']) check(name, read(name), globals.browser);
const html = read('index.html');
for (const match of html.matchAll(/<script(.*?)>([\s\S]*?)<\/script>/g)) {
  if (!match[2].trim()) continue;
  const line = html.slice(0, match.index).split('\n').length;
  check('index.html', match[2], { ...globals.browser, BRapp: 'readonly' },
    match[1].includes('module') ? 'module' : 'script', line - 1);
}
