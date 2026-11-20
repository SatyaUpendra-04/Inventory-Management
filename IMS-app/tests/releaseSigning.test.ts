/** Release builds use your own key when it is set up (plugins/withReleaseSigning.js). */
import { readFileSync } from 'fs';
import { join } from 'path';

// eslint-disable-next-line @typescript-eslint/no-require-imports
const { addReleaseSigning } = require('../plugins/withReleaseSigning');

const generated = readFileSync(join(__dirname, 'fixtures', 'app-build.gradle'), 'utf8');

it('adds a release signing config and uses it only when the key is set up', () => {
  const out: string = addReleaseSigning(generated);
  expect(out).toContain("if (project.hasProperty('IMS_RELEASE_STORE_FILE'))");
  expect(out).toContain('storeFile file(IMS_RELEASE_STORE_FILE)');
  expect(out).toContain("signingConfig project.hasProperty('IMS_RELEASE_STORE_FILE') ? signingConfigs.release : signingConfigs.debug");
  expect(out.match(/signingConfig signingConfigs\.debug/g)).toHaveLength(1); // debug builds unchanged
  expect(out).not.toMatch(/IMS_RELEASE_STORE_PASSWORD\s*=/); // no secret in the file
  expect(addReleaseSigning(out)).toBe(out); // running prebuild again changes nothing
});

it('refuses quietly broken output if the generated file ever changes shape', () => {
  expect(() => addReleaseSigning('android { }')).toThrow(/update plugins/);
});
