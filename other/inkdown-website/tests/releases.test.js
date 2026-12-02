import test from 'node:test';
import assert from 'node:assert/strict';

import {
  classifyAsset,
  detectVisitorPlatform,
  findDownload,
  formatDate,
  groupReleaseAssets,
  humanSize,
  nextPageUrl,
  summarizeReleaseBody,
} from '../app.js';

test('classifyAsset recognises platform installers', () => {
  assert.equal(classifyAsset('Inkdown_1.0.0_aarch64.dmg'), 'macos');
  assert.equal(classifyAsset('Inkdown Lite_1.0.0_x64.dmg'), 'macos');
  assert.equal(classifyAsset('Inkdown_1.0.0_x64-setup.exe'), 'windows');
  assert.equal(classifyAsset('Inkdown Lite_1.0.0_amd64_en-US.msi'), 'windows');
  assert.equal(classifyAsset('Inkdown Lite_1.0.0_amd64.deb'), 'linux');
  assert.equal(classifyAsset('Inkdown Lite-1.0.0-1.x86_64.rpm'), 'linux');
  assert.equal(classifyAsset('Inkdown Lite_1.0.0_amd64.AppImage'), 'linux');
});

test('classifyAsset handles archives and ignores non-downloads', () => {
  assert.equal(classifyAsset('Inkdown.app.tar.gz'), 'macos');
  assert.equal(classifyAsset('Inkdown-macos.zip'), 'macos');
  assert.equal(classifyAsset('Inkdown-windows.zip'), 'windows');
  assert.equal(classifyAsset('Inkdown-linux.tar.gz'), 'linux');
  assert.equal(classifyAsset('Inkdown.zip'), 'other');

  assert.equal(classifyAsset('Inkdown_1.0.0_aarch64.dmg.sig'), null);
  assert.equal(classifyAsset('source code (zip)'.replace('source code', 'Source code')), null);
  assert.equal(classifyAsset('latest.json'), null);
  assert.equal(classifyAsset('checksums.sha256'), null);
  assert.equal(classifyAsset(''), null);
});

test('groupReleaseAssets keeps platform order and drops dead links', () => {
  const groups = groupReleaseAssets([
    { name: 'Inkdown.deb', browser_download_url: 'https://example.com/a.deb' },
    { name: 'Inkdown.dmg', browser_download_url: 'https://example.com/a.dmg' },
    { name: 'Inkdown.msi', browser_download_url: 'https://example.com/a.msi' },
    { name: 'Inkdown.dmg.sig', browser_download_url: 'https://example.com/a.sig' },
    { name: 'Old.dmg', browser_download_url: null },
  ]);

  assert.deepEqual(groups.map((group) => group.id), ['macos', 'windows', 'linux']);
  assert.deepEqual(groups.map((group) => group.label), ['macOS', 'Windows', 'Linux']);
  assert.equal(groups[0].assets.length, 1);
  assert.equal(groups[2].assets[0].name, 'Inkdown.deb');
});

test('humanSize formats byte counts compactly', () => {
  assert.equal(humanSize(0), '');
  assert.equal(humanSize(undefined), '');
  assert.equal(humanSize(900), '900 B');
  assert.equal(humanSize(1024), '1 KB');
  assert.equal(humanSize(4.9 * 1024 * 1024), '4.9 MB');
  assert.equal(humanSize(33 * 1024 * 1024), '33 MB');
  assert.equal(humanSize(2.5 * 1024 * 1024 * 1024), '2.5 GB');
});

test('summarizeReleaseBody removes makeup and truncates', () => {
  assert.equal(
    summarizeReleaseBody('## What is new\n\n**Ink** now opens `faster` and [links](https://example.com) work.'),
    'Ink now opens faster and links work.',
  );
  assert.equal(summarizeReleaseBody('## Only a heading'), 'Only a heading');
  assert.equal(summarizeReleaseBody(''), '');
  assert.equal(summarizeReleaseBody('   \n\n'), '');

  const long = summarizeReleaseBody(`**${'word '.repeat(100)}**`, 40);
  assert.equal(long.endsWith('…'), true);
  assert.equal(long.length <= 41, true);
});

test('findDownload prefers stable releases and the full app', () => {
  const releases = [
    {
      tag_name: 'v2.0.0-beta.1',
      prerelease: true,
      draft: false,
      assets: [{ name: 'Inkdown_2.0.0_aarch64.dmg', browser_download_url: 'https://example.com/beta.dmg' }],
    },
    {
      tag_name: 'v1.0.0',
      prerelease: false,
      draft: false,
      assets: [
        { name: 'Inkdown Lite_1.0.0_aarch64.dmg', browser_download_url: 'https://example.com/lite.dmg' },
        { name: 'Inkdown_1.0.0_aarch64.dmg', browser_download_url: 'https://example.com/full.dmg' },
      ],
    },
  ];

  const match = findDownload(releases, 'macos');
  assert.equal(match.release.tag_name, 'v1.0.0');
  assert.equal(match.asset.name, 'Inkdown_1.0.0_aarch64.dmg');

  assert.equal(findDownload(releases, 'windows'), null);
  assert.equal(findDownload(releases, 'other'), null);
});

test('detectVisitorPlatform handles desktop and mobile user agents', () => {
  assert.equal(detectVisitorPlatform({ platform: 'MacIntel' }), 'macos');
  assert.equal(detectVisitorPlatform({ userAgent: 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' }), 'windows');
  assert.equal(detectVisitorPlatform({ userAgent: 'Mozilla/5.0 (X11; Linux x86_64)' }), 'linux');
  assert.equal(detectVisitorPlatform({ userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X)' }), 'other');
  assert.equal(detectVisitorPlatform(null), 'other');
});

test('nextPageUrl reads GitHub pagination', () => {
  const header = '<https://api.github.com/repos/o/r/releases?page=2>; rel="next", <https://api.github.com/repos/o/r/releases?page=4>; rel="last"';
  assert.equal(nextPageUrl(header), 'https://api.github.com/repos/o/r/releases?page=2');
  assert.equal(nextPageUrl(''), null);
  assert.equal(nextPageUrl(undefined), null);
});

test('formatDate ignores invalid dates', () => {
  assert.equal(formatDate('not-a-date'), '');
  assert.notEqual(formatDate('2026-11-29T12:00:00Z'), '');
});
