const REPO = 'OliverWellstead/Inkdown';
const REPO_URL = `https://github.com/${REPO}`;
const RELEASES_URL = `${REPO_URL}/releases`;
const API_URL = `https://api.github.com/repos/${REPO}/releases?per_page=100`;

const PLATFORMS = {
  macos: { label: 'macOS', hint: 'Full canvas app', tag: 'macOS' },
  windows: { label: 'Windows', hint: 'Windows 10 & 11', tag: 'Windows' },
  linux: { label: 'Linux', hint: 'Debian, Fedora & AppImage', tag: 'Linux' },
  other: { label: 'Other builds', hint: 'Archives & extras', tag: 'All platforms' },
};

const PLATFORM_ORDER = ['macos', 'windows', 'linux', 'other'];

const KNOWN_EXTENSIONS = {
  '.dmg': 'macos',
  '.pkg': 'macos',
  '.app': 'macos',
  '.msi': 'windows',
  '.exe': 'windows',
  '.msix': 'windows',
  '.deb': 'linux',
  '.rpm': 'linux',
  '.appimage': 'linux',
};

function extensionOf(name) {
  const lower = String(name).toLowerCase();
  if (lower.endsWith('.tar.gz')) return '.tar.gz';
  const dot = lower.lastIndexOf('.');
  return dot >= 0 ? lower.slice(dot) : '';
}

/** Map a release asset to a platform group, or null when it is not a download. */
export function classifyAsset(name = '') {
  const lower = String(name).trim().toLowerCase();
  if (!lower) return null;
  if (/\.(sig|sha256|sha512|md5|asc)$/.test(lower)) return null;
  if (/^source(\s+code)?\b/.test(lower)) return null;
  if (extensionOf(lower) === '.json') return null;
  if (lower.endsWith('.app.tar.gz')) return 'macos';

  const extension = extensionOf(lower);
  if (KNOWN_EXTENSIONS[extension]) return KNOWN_EXTENSIONS[extension];

  if (extension === '.zip' || extension === '.tar.gz') {
    if (lower.includes('.app.') || /(^|[._-])(mac|macos|darwin|osx)([._-]|$)/.test(lower)) return 'macos';
    if (/(^|[._-])(win|windows|win32|win64)([._-]|$)/.test(lower)) return 'windows';
    if (/(^|[._-])(linux|ubuntu)([._-]|$)/.test(lower)) return 'linux';
    return 'other';
  }

  return 'other';
}

/** Group the assets of one release into the platform cards shown on the page. */
export function groupReleaseAssets(assets = []) {
  const groups = new Map();

  for (const asset of assets) {
    if (!asset?.browser_download_url) continue;
    const platform = classifyAsset(asset.name);
    if (!platform) continue;
    if (!groups.has(platform)) groups.set(platform, []);
    groups.get(platform).push(asset);
  }

  return PLATFORM_ORDER.filter((id) => groups.has(id)).map((id) => ({
    id,
    label: PLATFORMS[id].label,
    hint: PLATFORMS[id].hint,
    assets: groups.get(id),
  }));
}

/** Compact, locale-independent byte size such as "4.9 MB". */
export function humanSize(bytes) {
  const value = Number(bytes);
  if (!Number.isFinite(value) || value <= 0) return '';
  const units = ['B', 'KB', 'MB', 'GB'];
  let size = value;
  let unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit += 1;
  }
  const rounded = unit === 0 ? Math.round(size) : size >= 10 ? Math.round(size) : Math.round(size * 10) / 10;
  return `${rounded} ${units[unit]}`;
}

export function formatDate(iso) {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return '';
  return date.toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: 'numeric' });
}

/** First paragraph of a release body, with the loudest Markdown syntax removed. */
export function summarizeReleaseBody(body, limit = 320) {
  const text = String(body ?? '').replace(/\r\n/g, '\n').trim();
  if (!text) return '';

  const paragraphs = text.split(/\n{2,}/).map((paragraph) => paragraph.trim()).filter(Boolean);
  // Prefer real prose over a heading-only opening paragraph.
  const firstParagraph = paragraphs.find((paragraph) => !/^#{1,6}\s/.test(paragraph)) ?? paragraphs[0];
  if (!firstParagraph) return '';

  const plain = firstParagraph
    .replace(/<[^>]+>/g, '')
    .replace(/!\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
    .replace(/^#{1,6}\s+/gm, '')
    .replace(/^>\s?/gm, '')
    .replace(/^[-*+]\s+/gm, '• ')
    .replace(/`([^`]*)`/g, '$1')
    .replace(/\*\*([^*]+)\*\*/g, '$1')
    .replace(/__([^_]+)__/g, '$1')
    .replace(/~~([^~]+)~~/g, '$1')
    .replace(/[ \t]+/g, ' ')
    .trim();

  if (plain.length <= limit) return plain;
  return `${plain.slice(0, limit).replace(/[\s,;:.-]+$/, '')}…`;
}

function assetScore(asset) {
  const name = String(asset?.name ?? '').toLowerCase();
  let score = 0;
  if (!name.includes('lite')) score += 10;
  if (name.endsWith('.dmg')) score += 3;
  if (name.endsWith('.msi')) score += 2;
  if (name.endsWith('.appimage')) score += 2;
  if (name.endsWith('.exe')) score += 1;
  if (name.endsWith('.deb')) score += 1;
  return score;
}

/** Newest stable release with an asset for this platform, then any pre-release. */
export function findDownload(releases = [], platform) {
  if (!platform || platform === 'other') return null;

  const available = releases.filter((release) => release && !release.draft);
  const ordered = [
    ...available.filter((release) => !release.prerelease),
    ...available.filter((release) => release.prerelease),
  ];

  for (const release of ordered) {
    const assets = (release.assets ?? []).filter(
      (asset) => asset?.browser_download_url && classifyAsset(asset.name) === platform,
    );
    if (!assets.length) continue;
    assets.sort((left, right) => assetScore(right) - assetScore(left));
    return { release, platform, asset: assets[0] };
  }

  return null;
}

export function detectVisitorPlatform(navigatorLike) {
  if (!navigatorLike) return 'other';
  const source = [navigatorLike.userAgentData?.platform, navigatorLike.platform, navigatorLike.userAgent]
    .filter(Boolean)
    .join(' ')
    .toLowerCase();
  if (!source) return 'other';
  if (/iphone|ipad|ipod|android|mobile/.test(source)) return 'other';
  if (/mac|darwin/.test(source)) return 'macos';
  if (/win/.test(source)) return 'windows';
  if (/linux|x11|ubuntu|freebsd/.test(source)) return 'linux';
  return 'other';
}

export function nextPageUrl(linkHeader) {
  if (!linkHeader) return null;
  const match = /<([^>]+)>\s*;\s*rel="next"/.exec(linkHeader);
  return match ? match[1] : null;
}

function el(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}

function link(className, text, href) {
  const anchor = document.createElement('a');
  anchor.className = className;
  anchor.textContent = text;
  anchor.href = href;
  anchor.rel = 'noreferrer';
  return anchor;
}

function downloadIcon() {
  const ns = 'http://www.w3.org/2000/svg';
  const svg = document.createElementNS(ns, 'svg');
  svg.setAttribute('viewBox', '0 0 20 20');
  svg.setAttribute('class', 'asset-icon');
  svg.setAttribute('aria-hidden', 'true');
  svg.setAttribute('fill', 'none');
  svg.setAttribute('stroke', 'currentColor');
  svg.setAttribute('stroke-width', '1.7');
  svg.setAttribute('stroke-linecap', 'round');
  svg.setAttribute('stroke-linejoin', 'round');
  const path = document.createElementNS(ns, 'path');
  path.setAttribute('d', 'M10 2.5v9m0 0 3.2-3.2M10 11.5 6.8 8.3M3.5 14.5v1A1.5 1.5 0 0 0 5 17h10a1.5 1.5 0 0 0 1.5-1.5v-1');
  svg.append(path);
  return svg;
}

function assetMeta(asset) {
  const parts = [humanSize(asset.size), extensionLabel(asset.name)];
  const downloads = Number(asset.download_count);
  if (downloads > 0) parts.push(`${downloads.toLocaleString()} downloads`);
  return parts.filter(Boolean).join(' · ');
}

function extensionLabel(name) {
  const lower = String(name).toLowerCase();
  if (lower.endsWith('.tar.gz')) return 'tar.gz';
  if (lower.endsWith('.appimage')) return 'AppImage';
  const extension = extensionOf(lower).replace('.', '');
  return extension ? extension.toUpperCase() : 'file';
}

function renderAsset(asset) {
  const item = document.createElement('li');
  const anchor = document.createElement('a');
  anchor.className = 'asset';
  anchor.href = asset.browser_download_url;
  anchor.rel = 'noreferrer';

  const text = el('span', 'asset-text');
  text.append(el('span', 'asset-name', asset.name));
  const meta = assetMeta(asset);
  if (meta) text.append(el('span', 'asset-meta', meta));

  const arrow = el('span', 'asset-arrow', '↓');
  arrow.setAttribute('aria-hidden', 'true');

  anchor.append(downloadIcon(), text, arrow);
  item.append(anchor);
  return item;
}

function renderRelease(release, isLatest) {
  const article = el('article', 'release');

  const head = el('header', 'release-head');
  const heading = el('div', 'release-heading');
  const titleRow = el('div', 'release-title-row');
  const title = String(release.name ?? '').trim() || release.tag_name;
  titleRow.append(el('h3', 'release-name', title));
  if (isLatest) titleRow.append(el('span', 'pill pill-latest', 'Latest'));
  if (release.prerelease) titleRow.append(el('span', 'pill pill-pre', 'Pre-release'));

  const meta = el('p', 'release-meta');
  const published = release.published_at || release.created_at;
  if (published) {
    const time = document.createElement('time');
    time.dateTime = published;
    time.textContent = formatDate(published);
    meta.append(time);
    meta.append(el('span', 'meta-dot', '·'));
  }
  meta.append(el('span', null, release.tag_name));

  heading.append(titleRow, meta);
  head.append(heading);
  if (release.html_url) head.append(link('button button-ghost button-small', 'Release notes', release.html_url));
  article.append(head);

  const summary = summarizeReleaseBody(release.body);
  if (summary) article.append(el('p', 'release-summary', summary));

  const groups = groupReleaseAssets(release.assets);
  if (!groups.length) {
    article.append(el('p', 'asset-none', 'No downloadable files are attached to this release.'));
    return article;
  }

  const groupWrap = el('div', 'asset-groups');
  for (const group of groups) {
    const section = el('section', 'asset-group');
    const groupHead = el('div', 'asset-group-head');
    groupHead.append(el('h4', null, group.label), el('span', null, group.hint));

    const list = el('ul', 'asset-list');
    for (const asset of group.assets) list.append(renderAsset(asset));
    section.append(groupHead, list);
    groupWrap.append(section);
  }
  article.append(groupWrap);
  return article;
}

function renderEmpty(container) {
  const box = el('div', 'download-empty');
  box.append(el('h3', null, 'No releases published yet.'));
  box.append(
    el(
      'p',
      null,
      'The first Inkdown builds will appear here automatically as soon as they are published on GitHub.',
    ),
  );
  const actions = el('div', 'empty-actions');
  actions.append(link('button button-primary button-small', 'Browse the repository', REPO_URL));
  actions.append(link('button button-ghost button-small', 'Releases on GitHub', RELEASES_URL));
  box.append(actions);
  container.replaceChildren(box);
}

function renderError(container, retry) {
  const box = el('div', 'download-empty');
  box.append(el('h3', null, 'The release list could not be loaded.'));
  box.append(
    el(
      'p',
      null,
      'GitHub may be rate-limiting this request, or the network is unavailable. The releases page itself is always up to date.',
    ),
  );
  const actions = el('div', 'empty-actions');
  actions.append(link('button button-primary button-small', 'Open GitHub Releases', RELEASES_URL));
  const retryButton = el('button', 'button button-ghost button-small', 'Try again');
  retryButton.type = 'button';
  retryButton.addEventListener('click', retry);
  actions.append(retryButton);
  box.append(actions);
  container.replaceChildren(box);
}

function updateHeroEmpty() {
  const button = document.getElementById('hero-download');
  const label = document.getElementById('hero-download-label');
  const platformTag = document.getElementById('hero-download-platform');
  const note = document.getElementById('hero-download-note');
  if (!button || !label || !platformTag || !note) return;
  button.href = '#downloads';
  label.textContent = 'View downloads';
  platformTag.textContent = 'No builds yet';
  note.textContent = 'No releases published yet · The source is on GitHub';
}

function updateHero(releases) {
  const button = document.getElementById('hero-download');
  const label = document.getElementById('hero-download-label');
  const platformTag = document.getElementById('hero-download-platform');
  const note = document.getElementById('hero-download-note');
  if (!button || !label || !platformTag || !note) return;

  if (!releases.length) {
    updateHeroEmpty();
    return;
  }

  const platform = detectVisitorPlatform(globalThis.navigator);
  if (platform === 'other') {
    const latest = releases.find((release) => !release.prerelease) ?? releases[0];
    button.href = latest.html_url ?? RELEASES_URL;
    label.textContent = 'View latest release';
    platformTag.textContent = 'All platforms';
    note.textContent = `${latest.tag_name} · Choose the build for your system below`;
    return;
  }

  const match = findDownload(releases, platform);
  if (!match) {
    const latest = releases.find((release) => !release.prerelease) ?? releases[0];
    button.href = latest.html_url ?? RELEASES_URL;
    label.textContent = 'View latest release';
    platformTag.textContent = PLATFORMS[platform].tag;
    note.textContent = 'No build for this platform yet · See every file on GitHub';
    return;
  }

  const { asset, release } = match;
  button.href = asset.browser_download_url;
  label.textContent = 'Download Inkdown';
  platformTag.textContent = PLATFORMS[platform].tag;

  const details = [release.tag_name, humanSize(asset.size)].filter(Boolean).join(' · ');
  note.textContent = `${details} · Free and open source · Apache 2.0`;
}

async function fetchReleases() {
  const releases = [];
  let url = API_URL;

  for (let page = 0; url && page < 10; page += 1) {
    const response = await fetch(url, { headers: { Accept: 'application/vnd.github+json' } });
    if (!response.ok) {
      const error = new Error(`GitHub responded with ${response.status}`);
      error.status = response.status;
      throw error;
    }

    const batch = await response.json();
    if (!Array.isArray(batch)) throw new Error('Unexpected release response');
    releases.push(...batch.filter((release) => release && !release.draft && release.tag_name));
    if (!batch.length) break;
    url = nextPageUrl(response.headers.get('link'));
  }

  return releases;
}

async function loadReleases() {
  const container = document.getElementById('releases');
  const status = document.getElementById('release-status');
  if (!container || !status) return;

  status.textContent = 'Loading the release list…';
  container.setAttribute('aria-busy', 'true');

  try {
    const releases = await fetchReleases();
    container.removeAttribute('aria-busy');

    if (!releases.length) {
      renderEmpty(container);
      updateHeroEmpty();
      status.textContent = '0 published releases';
      return;
    }

    const latest = releases.find((release) => !release.prerelease) ?? releases[0];
    container.replaceChildren();
    for (const release of releases) {
      container.append(renderRelease(release, release.id === latest.id));
    }

    status.textContent = `${releases.length} ${releases.length === 1 ? 'release' : 'releases'} · newest ${releases[0].tag_name}`;
    updateHero(releases);
  } catch (error) {
    container.removeAttribute('aria-busy');
    renderError(container, loadReleases);
    status.textContent = 'Release list unavailable.';
    console.error('Inkdown homepage: could not load releases', error);
  }
}

if (typeof document !== 'undefined') {
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', loadReleases, { once: true });
  } else {
    loadReleases();
  }
}
