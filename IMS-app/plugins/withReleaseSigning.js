/**
 * Signs release builds with your own key when it is set up, instead of the shared debug key.
 *
 * The key never lives in this project. scripts/make-release-key.ps1 creates it once, in
 * %USERPROFILE%\.ims\ims-release.jks, and writes these four lines to
 * %USERPROFILE%\.gradle\gradle.properties (also outside the project):
 *   IMS_RELEASE_STORE_FILE, IMS_RELEASE_STORE_PASSWORD, IMS_RELEASE_KEY_ALIAS, IMS_RELEASE_KEY_PASSWORD
 * Without them, release builds stay signed with the debug key (fine for testing only).
 */
const { withAppBuildGradle } = require('expo/config-plugins');

const RELEASE_CONFIG = `
        release {
            if (project.hasProperty('IMS_RELEASE_STORE_FILE')) {
                storeFile file(IMS_RELEASE_STORE_FILE)
                storePassword IMS_RELEASE_STORE_PASSWORD
                keyAlias IMS_RELEASE_KEY_ALIAS
                keyPassword IMS_RELEASE_KEY_PASSWORD
            }
        }`;

const DEBUG_CONFIG = /signingConfigs\s*\{[\s\S]*?keyPassword 'android'\s*\n\s*\}/;
const RELEASE_USES_DEBUG = /(release\s*\{\s*\n(?:\s*\/\/.*\n)*\s*)signingConfig signingConfigs\.debug/;
const CHOOSE = "signingConfig project.hasProperty('IMS_RELEASE_STORE_FILE') ? signingConfigs.release : signingConfigs.debug";

/** The change to android/app/build.gradle (separate, so it can be tested). */
function addReleaseSigning(gradle) {
  if (gradle.includes('IMS_RELEASE_STORE_FILE')) return gradle; // already done
  const out = gradle
    .replace(DEBUG_CONFIG, (match) => `${match}${RELEASE_CONFIG}`)
    .replace(RELEASE_USES_DEBUG, (_match, before) => `${before}${CHOOSE}`);
  if (!out.includes('signingConfigs.release') || !out.includes('storeFile file(IMS_RELEASE_STORE_FILE)')) {
    throw new Error('withReleaseSigning: the generated build.gradle has changed; update plugins/withReleaseSigning.js');
  }
  return out;
}

function withReleaseSigning(config) {
  return withAppBuildGradle(config, (cfg) => {
    cfg.modResults.contents = addReleaseSigning(cfg.modResults.contents);
    return cfg;
  });
}

module.exports = withReleaseSigning;
module.exports.addReleaseSigning = addReleaseSigning;
