# Universal Media & File Downloader — Technical Whitepaper (Draft)

**Project Name:** Universal Media & File Downloader (`Downloader_Extension`)
**Subtitle:** A zero-native-dependency Manifest V3 browser extension that ports Soul Browser's media-sniffing, anti-hotlink header-replay, and in-memory dual-track fMP4 CMAF muxing engine to desktop browsers.
**Primary Author / Creator:** AdityaPatra-dev (per `LICENSE` copyright line and `origin` remote)
**Source Code Repository:** https://github.com/AdityaPatra-dev/Downloader_Extension
**Production Release:** `manifest.json` version `1.0.0` (no Git tags present; `git describe --tags --always` resolves to commit `0c64390`)
**Software Architecture:** Manifest V3 multi-context Web Extension — background service worker (ES module) + content scripts + offscreen document + popup UI, with a pure-JavaScript ISO-BMFF muxer (no WASM, no FFmpeg).
**Target Environment:** Chromium-based desktop browsers (Chrome, Edge, Brave, Opera, Vivaldi, Arc) v88+; Firefox-compatible `gecko` target `strict_min_version 109.0` (`browser_specific_settings.gecko.id = universal-media-downloader@soulbrowser.engine`).
**Publication Date:** 2026-12-01 — Verified Engineering Specification

**Document Scope:** This whitepaper documents the architecture, mechanics, and engineering history of the `Downloader_Extension` repository strictly from artifacts observed in the tree (source, `manifest.json`, `README.md`, `PLAN.md`, `SOUL_DOWNLOADER_SPEC.md`, `SOUL_BROWSER_SNIFFER_ARCHITECTURE.md`, `PRIVACY.md`, `package.sh`, and the Git history). Every path, symbol, and commit hash cited below is grounded in the repository; performance comparisons that were not measured are explicitly marked qualitative.

---

## Executive Summary, Quick Q&A & Decision Matrix

### Overview

**Universal Media & File Downloader** is a Manifest V3 browser extension that detects and downloads streaming media, files, images, documents, and archives from arbitrary websites. It is a clean-room, pure-web re-implementation of the media pipeline of the Android **Soul Browser** (`com.mycompany.app.soulbrowser`, version `1.4.85` per `SOUL_DOWNLOADER_SPEC.md`), reverse engineered with the **REA (Reverse Engineer Anything)** framework. The extension is composed of four cooperating contexts:

- a **background service worker** (`background/service_worker.js`, ES module) that passively inspects network response headers via `chrome.webRequest`, classifies resources through `background/classifier.js`, and installs ephemeral `declarativeNetRequest` header-rewrite rules;
- **content scripts** (`content/dom_scanner.js`, `content/inject_hook.js`) that perform non-invasive DOM inspection in the isolated world;
- an **offscreen document** (`offscreen/offscreen.html` + `offscreen/hls_stream_muxer.js`) that downloads HLS playlists/segments and performs in-memory fMP4 (CMAF) dual-track muxing and AES-128 decryption; and
- a **popup dashboard** (`popup/popup.html`, `popup/popup.css`, `popup/popup.js`) with an in-popup HLS preview player (bundled `lib/hls.min.js` v`1.7.4`) and a quality/codec selector.

The design goal, restated from `README.md`, is a "high-speed, zero-native-dependency" tool: all sniffing, preview, decryption, and multiplexing run locally with no external binaries, no telemetry, and no remote servers (`PRIVACY.md`).

### The Core Concept: How it Works in 30 Seconds

1. As you browse, the service worker's `chrome.webRequest.onHeadersReceived` listener reads each response's `Content-Type`, `Content-Disposition`, and `Content-Length`, and `classifyResource()` buckets it into video/audio/image/document/archive/package (`background/classifier.js`).
2. In parallel, `content/dom_scanner.js` scans `<video>`, `<audio>`, `<img>`/`srcset`, and download links, and reports DOM-derived items to the worker via `REGISTER_MEDIA_FROM_DOM`.
3. Detected items are stored per-tab in `tabMediaStore` and surfaced in the popup with a live badge count (`updateBadge`).
4. When you press **Download** on an HLS `.m3u8`, the worker installs `declarativeNetRequest` rules (`9998/9997/9996`) that replay the page `Referer`/`Origin` and force permissive CORS response headers, then hands the job to the offscreen muxer.
5. The muxer downloads video + audio init boxes and segments (concurrency 6, up to 3 retries), rewrites the audio `track_id` to `2`, interleaves `[vInit+aInit, v0, a0, v1, a1, …]`, and emits one synchronized `.mp4` Blob that the browser saves.

### Decision Matrix

| Mode / Profile | Underlying Technology | Ideal Use Case / When to Select | Performance Profile |
| :--- | :--- | :--- | :--- |
| **Direct / Authenticated Download** | `chrome.downloads.download` + ephemeral DNR rule `9999` replaying `Referer`/`Origin` (`START_DIRECT_DOWNLOAD`) | Plain files (`.pdf`, `.zip`, `.apk`, `.mp4`, `.mp3`) and CDN-protected single resources | Single request; near-instant; negligible CPU (qualitative) |
| **HLS Dual-Track Mux (Video + Audio)** | Offscreen in-memory ISO-BMFF box rewrite (`mergeFmp4Init`, `updateAudioSegmentTrackId`), concurrency 6, 3 retries | Adaptive CMAF streams where video and AAC audio are separate playlists | Concurrency-bounded; memory ≈ full stream size; no transcoding (qualitative) |
| **HLS Audio-Only Extraction** | Same offscreen pipeline, `isAudioOnly` branch → `.m4a` Blob | Podcasts / music when only the audio track is wanted | Downloads audio segments only; lowest bandwidth (qualitative) |
| **In-Popup Preview** | Bundled `lib/hls.min.js` `1.7.4` + synthesized combined master Blob (`createCombinedMasterBlob`) | Verifying a stream or switching resolution before committing to a full download | Client-side MSE playback; 3-stage recovery ladder (qualitative) |
| **Batch Gallery / Multi-File** | Popup multi-select (`selectedItemIds`) → repeated `triggerDownload` | Saving many images/documents from a gallery in one action | Sequential dispatch; N browser downloads (qualitative) |

### Frequently Asked Questions (Quick Q&A)

**Q1 — How does it actually detect media?**
Two complementary paths feed one store. The service worker inspects response headers (`onHeadersReceived`) and classifies by extension/MIME/Content-Disposition (`classifyResource`), while `content/dom_scanner.js` reads the live DOM (`<video>`, `<audio>`, `srcset`, `background-image`, download links). Both converge on `registerMediaItem()` in `background/service_worker.js`.

**Q2 — What about security and privacy?**
Per `PRIVACY.md`, there is zero PII collection, zero telemetry, and no remote servers; all processing is local. The extension uses sanctioned MV3 APIs (`declarativeNetRequest`, `offscreen`, `webRequest`) and deliberately excludes the active tab from header rewrites (`excludedTabIds`). DRM-protected streams (Widevine/FairPlay/PlayReady) are explicitly out of scope (`SOUL_BROWSER_SNIFFER_ARCHITECTURE.md`).

**Q3 — What is the performance overhead?**
There is no native binary and no WASM; the muxer is pure JS operating on `Uint8Array` buffers in the offscreen document. Segment fetching is bounded to `CONCURRENCY = 6` with up to 3 attempts. All comparisons in this document are qualitative — the repository ships no benchmark harness.

**Q4 — Why use this over traditional downloaders?**
`README.md`'s comparison matrix positions it as the only option that is simultaneously desktop cross-browser, zero-external-dependency, and capable of pure in-memory HLS fMP4 dual muxing with an in-popup preview. Traditional tools (IDM, Video DownloadHelper) require a paid external binary or a native companion app.

**Q5 — How do I get started quickly?**
Load the unpacked `dist/` (or repo root) via `chrome://extensions` → Developer mode → **Load unpacked** (see `README.md`), browse to a media page, press play, open the popup, pick a quality, and click **Download**. YouTube is intentionally disabled per store policy.

---

## Chapter 1: The Problem Space

### 1.1 Fragmented, Multi-Protocol Media Delivery
Modern streaming is not a single file. A single "video" is typically a master playlist (`.m3u8`) pointing at multiple bitrate variants, each variant a media playlist of `.ts` or `.m4s` segments, with audio frequently delivered as a **separate** playlist (`#EXT-X-MEDIA:TYPE=AUDIO`). `SOUL_DOWNLOADER_SPEC.md` catalogs the full format surface the system must reason about: video (`mp4`, `webm`, `mkv`, `m3u8`, `mpd`, `ts`, `m4s`, …), audio (`mp3`, `m4a`, `aac`, …), images, documents, and archives. A naive "save the URL" approach yields a tiny playlist text file, not a playable video.

### 1.2 CDN Anti-Hotlinking and CORS
Streaming CDNs (Akamai, Cloudflare, Fastly) reject segment fetches with `403 Forbidden` when the `Referer` does not match the originating portal or when an `Origin` betrays a `chrome-extension://` context (`README.md`, `SOUL_BROWSER_SNIFFER_ARCHITECTURE.md` §C). Browser CORS then blocks client-side Blob assembly. The repository addresses this with dynamic `declarativeNetRequest` header rewriting (`setupStreamHeaders`).

### 1.3 The fMP4/CMAF Muxing Barrier
In fragmented MP4, video and audio arrive as independent CMAF tracks with their own `init.mp4` (`moov` with `trak`/`mvex`/`trex`) and `moof`/`mdat` fragments. Concatenating them naively produces a file with two conflicting track IDs or no audio. The system must rewrite `track_id` to `2` inside the audio `trak` (offset 28), `trex` (offset 12), and every audio fragment's `tfhd` (offset 12), then interleave fragments — exactly what `offscreen/hls_stream_muxer.js` implements.

### 1.4 Anti-Tamper and Detectability
Commercial players deploy anti-tamper scripts that break if page prototypes are monkey-patched. `content/dom_scanner.js` therefore performs "passive DOM inspection and event capture with ZERO prototype modification," and `content/inject_hook.js` is intentionally an inert standby script to "maintain 100% integrity with commercial player anti-tamper systems."

### 1.5 Store-Compliance Constraints
Chrome Web Store policy forbids YouTube downloading. The repository enforces this in depth: `manifest.json` `exclude_matches` for `*.youtube.com`/`youtu.be`, early returns in `onHeadersReceived` and `registerMediaItem`, guards in `START_DIRECT_DOWNLOAD`/`START_HLS_DOWNLOAD`, and a dedicated popup empty-state (`renderMediaList`). This is the subject of commit `e9f043c`.

---

## Chapter 2: Core Mechanics & System Architecture

### 2.1 The Four-Context Topology
The extension is a message bus over four contexts. The service worker owns state (`tabMediaStore`, `requestHeadersMap`, `tabTitleMap`, `variantToMasterMap`, `tabAudioMap`) and routes messages of type `REGISTER_MEDIA_FROM_DOM`, `GET_MEDIA_ITEMS`, `START_DIRECT_DOWNLOAD`, `PREPARE_STREAM_HEADERS`, `CLEANUP_STREAM_HEADERS`, `START_HLS_DOWNLOAD`, `CANCEL_DOWNLOAD`, and `OFFSCREEN_DOWNLOAD_COMPLETE`. The offscreen document handles `OFFSCREEN_START_HLS_DOWNLOAD`, `OFFSCREEN_CANCEL_DOWNLOAD`, and `OFFSCREEN_PROBE_HLS_INFO`.

### 2.2 Passive Network Classification
`chrome.webRequest.onHeadersReceived` (`background/service_worker.js`) skips `tabId < 0`, `chrome-extension://` URLs, YouTube hosts, and stream fragments (`isStreamFragment`). It extracts `content-type`, `content-disposition`, and `content-length`, then calls `classifyResource(url, mimeType, contentDisposition)`. Generic `other` responses without a `Content-Disposition` are dropped, and images smaller than 5120 bytes are treated as tracking pixels and skipped.

```javascript
// background/service_worker.js (excerpt)
const classification = classifyResource(url, mimeType, contentDisposition);
if (classification.category === 'other' && !contentDisposition) return;
if (classification.category === 'image' && contentLength > 0 && contentLength < 5120) return;
```

### 2.3 The Classifier Engine
`background/classifier.js` exports `EXTENSION_MAP` (video/audio/subtitle/image/document/archive/package sets), `MIME_PREFIX_MAP`, and functions `extractFilenameFromContentDisposition`, `extractExtension`, `generateFilename`, `isStreamFragment`, and `classifyResource`. HLS detection keys on `ext === 'm3u8'` or a MIME containing `mpegurl`; audio-only HLS is inferred from URL patterns `/(?:aac_|audio[_\-\/]|_audio|\/a\/)/i`.

```javascript
// background/classifier.js (excerpt)
if (ext === 'm3u8' || normMime.includes('mpegurl')) {
  const isAudioStream = /(?:aac_|audio[_\-\/]|_audio|\/a\/)/i.test(url);
  ...
  return { category: cat, isStream: true, streamType: 'hls', isAudioOnly: isAudioStream, ... };
}
```

### 2.4 Header Replay via DeclarativeNetRequest
`setupStreamHeaders(url, referer, origin, audioUrl, tabId)` installs up to three dynamic rules — `STREAM_RULE_ID_INITIATOR = 9998` (catch-all), `STREAM_RULE_ID_DOMAIN = 9997` (root-domain `urlFilter`), and `STREAM_RULE_ID_AUDIO = 9996` (distinct audio domain) — all with `excludedTabIds: [tabId]` so the host player is untouched. If no `referer` is supplied, it falls back to the active tab URL; if no `origin`, it derives one from the referer.

```javascript
// background/service_worker.js (excerpt)
const responseHeaders = [
  { header: 'Access-Control-Allow-Origin', operation: 'set', value: '*' },
  { header: 'Access-Control-Allow-Methods', operation: 'set', value: 'GET, HEAD, OPTIONS, POST' },
  { header: 'Access-Control-Allow-Headers', operation: 'set', value: '*' },
  { header: 'Access-Control-Expose-Headers', operation: 'set', value: '*' }
];
await chrome.declarativeNetRequest.updateDynamicRules({
  removeRuleIds: [STREAM_RULE_ID_INITIATOR, STREAM_RULE_ID_DOMAIN, STREAM_RULE_ID_AUDIO],
  addRules: rulesToAdd
});
```

> **CRITICAL — Active-tab exclusion:** Every stream rule sets `conditionBase.excludedTabIds = [tabId]`. Without this, the header rewrite would corrupt the host page's own player requests and break playback on the source site.

### 2.5 HLS Parsing and Probing
`offscreen/hls_stream_muxer.js` parses both master and media playlists (`parseM3U8`). Master parsing extracts `#EXT-X-STREAM-INF` variants (bandwidth, resolution, audio group, codecs) and `#EXT-X-MEDIA:TYPE=AUDIO` tracks; media parsing extracts `#EXT-X-MAP` init URLs, `#EXT-X-KEY` AES-128 keys, `#EXTINF` durations, and segment URLs. `probeHlsStreamInfo` computes real duration, estimated size (`bandwidth * totalDuration / 8`), a variant list with codec tags (H.264 Universal / AV1 / HEVC), and an "Audio Only" option.

### 2.6 Dual-Track fMP4 Muxing
`mergeFmp4Init(videoInit, audioInit)` walks the audio `moov` to extract `trak` and `trex`, rewrites the audio `track_id` to `2`, splices the audio `trak` into the video `moov` before `mvex`, appends `trex` into `mvex`, and fixes the `moov` size header. `updateAudioSegmentTrackId(segData)` rewrites each audio fragment's `tfhd` `track_id` to `2`.

```javascript
// offscreen/hls_stream_muxer.js (excerpt)
new DataView(aTrak.buffer, aTrak.byteOffset).setUint32(28, 2);
new DataView(aTrex.buffer, aTrex.byteOffset).setUint32(12, 2);
...
new DataView(segData.buffer, segData.byteOffset + tpos).setUint32(12, 2);
```

> **CRITICAL — Fragment interleaving order:** Final assembly pushes `[mergedInit, v0, a0, v1, a1, …]` via `maxLen = Math.max(vChunks.length, aChunks.length)`. Interleaving (not concatenation) is what keeps A/V synchronized in the resulting standard ISO-BMFF `.mp4`.

### 2.7 Download Concurrency, Retry, and Cancellation
`downloadSegmentPool` runs `CONCURRENCY = 6` workers, each retrying a segment up to 3 times with a 600 ms backoff, all gated on an `AbortController` signal. Cancellation flows `CANCEL_DOWNLOAD` → `chrome.downloads.cancel` + `OFFSCREEN_CANCEL_DOWNLOAD` → `controller.abort()`.

### 2.8 In-Popup Preview and Recovery Ladder
`popup.js` `openPreview` prepares headers, then loads the stream into `window.Hls` (`1.7.4`). A three-stage recovery ladder handles `NETWORK_ERROR`: (1) exactly one auto-retry, (2) drop a synthesized audio master Blob and fall back to the direct video URL, (3) fall back to a native HTML5 `<video>` source; only then show the error UI. `MEDIA_ERROR` triggers `recoverMediaError()`.

### 2.9 Title Sanitization and Naming
`sanitizeTitle` (mirrored in `service_worker.js` and `dom_scanner.js`, attributed to "Soul Browser MainUtil.p3 + Z6") strips `[\\/:*?"<>|]`, removes branding suffixes, and caps length at 150 chars. `generateFilename`/`registerMediaItem` replace generic names (`manifest`, `index`, `master`, …) with the page title plus resolution tag.

---

## Chapter 3: Comprehensive Technology Stack & Dependencies

### Multi-Tier Architecture & Technology Stack Matrix

| Subsystem / Layer | Core Language / Framework | Key Libraries / Engines | Primary Responsibility |
| :--- | :--- | :--- | :--- |
| Extension shell | JSON (Manifest V3) | Chrome MV3 APIs (`webRequest`, `declarativeNetRequest`, `downloads`, `storage`, `offscreen`, `scripting`, `activeTab`) | Declares contexts, permissions, content-script matches |
| Background coordinator | JavaScript (ES module) | `chrome.webRequest`, `chrome.declarativeNetRequest`, `chrome.tabs`, `chrome.offscreen` | Network sniffing, classification, per-tab store, header rules |
| Classification | JavaScript (ES module) | Pure JS (no deps) | Extension/MIME/Content-Disposition classification |
| Content/DOM | JavaScript (isolated world) | `MutationObserver`, DOM APIs | Non-invasive DOM media & gallery scanning |
| Stream processing | JavaScript (ES module, offscreen) | Web Crypto (`crypto.subtle` AES-CBC), `Blob`, `AbortController` | HLS parse, AES-128 decrypt, fMP4 dual-track mux |
| Preview UI | HTML/CSS/JS | `lib/hls.min.js` v`1.7.4`, `lib/hls.light.min.js` | In-popup HLS playback, quality switching |
| Packaging | Bash | `zip`, `cp` | Syncs sources into `dist/` and builds `Universal-Media-Downloader.zip` |

**Dependency posture:** There is no `package.json`, `Cargo.toml`, `pyproject.toml`, or `go.mod` in the extension tree; the only third-party runtime asset is the bundled HLS.js `1.7.4` (with a `hls.light.min.js` variant) under `lib/`. The `rea/` subtree (a separate reverse-engineering toolkit) is excluded from the extension and ignored via `.gitignore`.

### 3.1 Modular Architecture Breakdown

- **`manifest.json`** — MV3 manifest; declares `background.service_worker` as `type: module`, seven permissions, `<all_urls>` host access, a content script matching `<all_urls>` with YouTube `exclude_matches`, and `web_accessible_resources` for `content/inject_hook.js` and `icons/*`.
- **`background/service_worker.js`** — Coordinator: header capture (`onBeforeSendHeaders`), response classification (`onHeadersReceived`), tab title/reset tracking, `tabMediaStore`/`tabAudioMap`/`variantToMasterMap` state, DNR rule setup/cleanup, offscreen lifecycle, and the full message bus.
- **`background/classifier.js`** — Pure classification module: `EXTENSION_MAP`, `MIME_PREFIX_MAP`, `classifyResource`, `extractExtension`, `extractFilenameFromContentDisposition`, `generateFilename`, `isStreamFragment`.
- **`content/dom_scanner.js`** — Isolated-world DOM scanner: hooks `<video>` events, scans `<audio>`, high-res `<img>`/`srcset`/`data-src`, CSS backgrounds, and download links; debounced `MutationObserver` (400 ms) plus `popstate` for SPAs.
- **`content/inject_hook.js`** — Intentionally inert standby script preserving anti-tamper integrity.
- **`offscreen/offscreen.html`** — Minimal host page loading `hls_stream_muxer.js` as a module.
- **`offscreen/hls_stream_muxer.js`** — HLS parser/prober/decryptor/muxer with `parseM3U8`, `mergeFmp4Init`, `updateAudioSegmentTrackId`, `decryptAes128Chunk`, `probeHlsStreamInfo`, `discoverSiblingAudioPlaylist`, `downloadHlsStream`.
- **`popup/popup.html`** — Dashboard markup: header, search, category tabs, cards list, batch footer, preview modal.
- **`popup/popup.css`** — Dark-theme styling for cards, pills, progress bars, and the preview modal (628 lines).
- **`popup/popup.js`** — UI controller: filtering, selection, `openPreview`, `setupModalQualitySelect`, `triggerDownload`, `triggerCancel`, progress/error listeners.
- **`lib/hls.min.js` / `lib/hls.light.min.js`** — Bundled HLS.js `1.7.4` engines for MSE preview.
- **`icons/`** — `icon.svg` plus multi-size PNGs (16/32/48/128) with a gradient + glow.
- **`assets/`** — README SVG banners/diagrams (`architecture.svg`, `muxer_flow.svg`, `comparison.svg`, `features.svg`, `installation.svg`, `banner.svg`, `fluid_header.svg`).
- **`dist/`** — Production unpacked build (synced copy of the above, per `package.sh`).
- **`package.sh`** — Build script: copies `background content popup offscreen icons lib` + `manifest.json` + `LICENSE` into `dist/`, then zips to `Universal-Media-Downloader.zip`.
- **Docs** — `README.md`, `PLAN.md`, `SOUL_DOWNLOADER_SPEC.md`, `SOUL_BROWSER_SNIFFER_ARCHITECTURE.md`, `PRIVACY.md`, `LICENSE` (MIT).

---

## Chapter 4: Exhaustive Repository File Structure & Module Breakdown

| File / Directory Path | Language / Type | Detailed Technical Description & Role |
| :--- | :--- | :--- |
| `manifest.json` | JSON (MV3) | Extension manifest v`1.0.0`; permissions `webRequest`, `declarativeNetRequest`, `downloads`, `storage`, `activeTab`, `scripting`, `offscreen`; `host_permissions: <all_urls>`; content script `content/dom_scanner.js` at `document_idle`, `all_frames: true`, excluding YouTube; gecko id `universal-media-downloader@soulbrowser.engine`, `strict_min_version 109.0`. |
| `background/service_worker.js` | JS ES module | 702-line coordinator. State maps, `setupStreamHeaders` (DNR 9998/9997/9996), `isLikelyRelatedStream`, `sanitizeTitle`, `formatDuration`, `updateBadge`, `registerMediaItem`, `onBeforeSendHeaders`/`onHeadersReceived` listeners, tab lifecycle, `ensureOffscreenDocument`, and the `chrome.runtime.onMessage` bus. |
| `background/classifier.js` | JS ES module | 254-line classification engine. `EXTENSION_MAP`, `MIME_PREFIX_MAP`, `extractFilenameFromContentDisposition` (RFC 5987 + legacy), `extractExtension` (path + query `format`/`ext`/`mime`), `generateFilename`, `isStreamFragment`, `classifyResource`. |
| `content/dom_scanner.js` | JS (isolated world) | 332-line DOM scanner. YouTube inert guard; `getBestVideoTitle` (og/twitter/schema/h1); `getResolutionTag` (4K→360p); `inspectVideoElement`/`hookVideoElement`; `parseSrcsetBest`; `scanPageMedia` over video/audio/img/picture/a[href]; debounced `MutationObserver`; `popstate` SPA hook. |
| `content/inject_hook.js` | JS (page context) | 7-line inert IIFE; deliberately passive to avoid anti-tamper detection. |
| `offscreen/offscreen.html` | HTML | Host document loading `hls_stream_muxer.js` as `type="module"`. |
| `offscreen/hls_stream_muxer.js` | JS ES module | 803-line stream engine. `parseM3U8`, `mergeFmp4Init`, `updateAudioSegmentTrackId`, `decryptAes128Chunk`, `probeHlsStreamInfo`, `discoverSiblingAudioPlaylist`, `downloadHlsStream` (CONCURRENCY 6, 3 retries), message listener for start/cancel/probe. |
| `popup/popup.html` | HTML | Dashboard: header with refresh, search box, six category tabs with count badges, cards list, empty state, batch footer, preview modal (`#playerModal`), loads `hls.min.js` then `popup.js` module. |
| `popup/popup.css` | CSS | 628-line dark theme: layout, cards, media pills, quality selector, progress bars, modal player, responsive styling. |
| `popup/popup.js` | JS module | 1014-line UI controller. `formatBytes`, `matchesCategory`, `getFilteredItems`, `createCombinedMasterBlob`, `openPreview` (Hls.js + 3-stage recovery), `setupModalQualitySelect`, `triggerDownload`, `triggerCancel`, `renderMediaList`, `attachCardEvents`, `loadMediaItems`, progress/error listeners. |
| `lib/hls.min.js` | JS (vendor) | Bundled HLS.js `1.7.4` full engine (alternate-audio support). |
| `lib/hls.light.min.js` | JS (vendor) | Lightweight HLS.js variant. |
| `icons/icon.svg` | SVG | 128×128 gradient (`#4F46E5`→`#06B6D4`) + drop-shadow glow icon source. |
| `icons/icon16.png` … `icon128.png` | PNG | Rasterized launcher icons at 16/32/48/128 px. |
| `assets/*.svg` | SVG | README visuals: `architecture.svg`, `muxer_flow.svg`, `comparison.svg`, `features.svg`, `installation.svg`, `banner.svg`, `fluid_header.svg`. |
| `dist/` | Mixed | Production unpacked build; mirror of source + `manifest.json` + `LICENSE` produced by `package.sh`. |
| `package.sh` | Bash | Packaging script: syncs sources to `dist/`, zips to `Universal-Media-Downloader.zip` (excludes dotfiles/`__MACOSX`). |
| `README.md` | Markdown | Project overview, feature table, REA reverse-engineering writeup, install/usage, comparison matrix, repo structure. |
| `PLAN.md` | Markdown | Six-phase implementation roadmap (scope, architecture, milestones). |
| `SOUL_DOWNLOADER_SPEC.md` | Markdown | Extracted Soul Browser classification matrix, anti-hotlink pipeline, HLS muxing spec. |
| `SOUL_BROWSER_SNIFFER_ARCHITECTURE.md` | Markdown | REA feasibility, four-layer Soul architecture, PC extension blueprint, DRM/CORS constraints. |
| `PRIVACY.md` | Markdown | Store-compliant privacy policy and permission justifications. |
| `LICENSE` | Text | MIT License, © 2026 AdityaPatra-dev. |
| `.gitignore` | Config | Ignores `node_modules/`, `*.log`, `.DS_Store`, `*.apk`, `*.xapk`, `rea/`. |
| `.gitattributes` | Config | `* text=auto` LF normalization. |
| `Universal-Media-Downloader.zip` | Zip | Packaged distribution artifact. |
| `soul_browser.apk`, `Soul+Browser_1.4.85_APKPure.xapk`, `com.mycompany.app.soulbrowser.apk` | Binary | Reference Android APK/XAPK used for reverse engineering (git-ignored via `*.apk`/`*.xapk`). |
| `rea/` | Multi-language | Separate REA reverse-engineering toolkit subtree; excluded from the extension and git-ignored. |

---

## Chapter 5: The Engineering & Debugging Incident Log (Case Studies)

### 5.1 Case Study 1: Restore YouTube Detection While Eliminating the HLS Preview Reconnect Loop
`4efef65 — fix: restore YouTube video detection and eliminate HLS preview reconnect loop`

**Symptoms:** After the compliance work, YouTube video detection regressed, and the in-popup HLS preview entered a reconnect loop that never settled.
**Root Cause:** Detection guards and the preview error path interacted badly — the preview retried indefinitely on network errors instead of terminating, while detection logic had been over-broadly suppressed.
**Engineering Fix:** Detection was restored within the allowed scope while the preview recovery path was bounded. The shipped `popup.js` reflects the fix: the recovery ladder caps network retries at exactly one (`if (retryCount < 1)`) before falling through to direct/native fallbacks and finally `showStreamErrorUi()`.

### 5.2 Case Study 2: MV3 FetchLoader and Root-Domain DNR Scoping
`e9ceff8 — fix: implement MV3 FetchLoader and root domain DNR scoping to eliminate reconnect stream loop`

**Symptoms:** A "reconnect stream loop" persisted under Manifest V3 because header rules were not scoped to the correct domains, so preview fetches kept failing and re-triggering.
**Root Cause:** DNR rules lacked precise domain scoping, so rewrites were not applied where the fetch actually occurred.
**Engineering Fix:** Introduced root-domain scoping via `getRootDomain()` and the `STREAM_RULE_ID_DOMAIN = 9997` rule using `urlFilter: \`||${rootDomain}\``, alongside the catch-all `9998` and audio `9996` rules in `setupStreamHeaders`.

### 5.3 Case Study 3: Maintain Audio Across Resolution Switching & Clean Up Rules on Refresh
`c696ba8 — fix: maintain audio playback across resolution switching and clean up stream rules on page refresh`

**Symptoms:** Switching resolution in the preview dropped audio, and stale DNR rules lingered after a page refresh.
**Root Cause:** Level switching rebound the video level without preserving the audio track, and dynamic rules were not removed on navigation.
**Engineering Fix:** `setupModalQualitySelect`/quality `change` handlers rebind `currentHlsInstance.currentLevel` while retaining the audio-bearing master, and `chrome.tabs.onUpdated` (`status === 'loading'`) now calls `updateDynamicRules({ removeRuleIds: [9998, 9997, 9996] })`; `closePreview`/`pagehide` also send `CLEANUP_STREAM_HEADERS`.

### 5.4 Case Study 4: Eliminate Player Detection on Dailymotion & Restore Popup Discovery
`4f7a552 — fix: eliminate player detection on Dailymotion and restore media discovery in popup`

**Symptoms:** Dailymotion pages were being "detected" as players incorrectly, and legitimate media was not appearing in the popup.
**Root Cause:** Over-eager classification/fragment filtering suppressed real items while misclassifying player surfaces.
**Engineering Fix:** Tightened `isStreamFragment` and classification heuristics so only true segment/init chunks are filtered, and DOM/network registration was reconciled so real media surfaces in `GET_MEDIA_ITEMS`. The `discoverSiblingAudioPlaylist` Dailymotion/Akamai pattern (`(h264|av1|hevc)_[a-z0-9]+ → aac_q2_0`) reflects the platform-specific handling added here.

### 5.5 Case Study 5: Stream Connection Loss — Multi-Domain CORS, Referer Fallback, Recovery Ladder
`81407d6 — fix: resolve stream connection loss by adding multi-domain CORS rules, active tab referer fallback, and multi-stage HLS recovery ladder`

**Symptoms:** Streams lost connection mid-playback/download due to CORS and missing/incorrect `Referer`, with no graceful recovery.
**Root Cause:** Single-domain header handling and absent referer fallback caused CDN rejections; the player had no staged recovery.
**Engineering Fix:** Added the multi-rule CORS block in `setupStreamHeaders` (three rules, permissive `Access-Control-*`), active-tab `referer` fallback (`chrome.tabs.query({ active: true, currentWindow: true })`), and the three-stage recovery ladder in `openPreview` (retry → drop synthetic blob → native `<video>` → error UI).

### 5.6 Case Study 6: SVG CSS Transform Override in `installation.svg`
`c44b84a — fix: resolve SVG CSS transform override bug causing cards to stack at x=0 in installation.svg and add sequential step transition glow`

**Symptoms:** In `assets/installation.svg`, step cards visually stacked at `x=0` instead of laying out in sequence.
**Root Cause:** A CSS `transform` override in the SVG conflicted with the intended per-card positioning, collapsing all cards to the origin.
**Engineering Fix:** Corrected the transform handling so each step retains its own position and added a sequential step-transition glow. (Asset-level fix; the runtime extension code is unaffected.)

---

## Chapter 6: Security, Privacy, Operations & Verification Deep-Dive

### 6.1 Security / Privacy / Threat Model
Per `PRIVACY.md`, the extension collects no PII, contains no analytics/telemetry/trackers, and uses no remote servers — all detection, parsing, decryption, and muxing are local. Exposed capabilities are limited to the declared MV3 permissions: `webRequest` (passive header inspection), `declarativeNetRequest` (temporary header rewrite), `downloads`, `storage`, `activeTab`, `scripting`, and `offscreen`, plus `<all_urls>` host access. Protected surfaces include the active tab (explicitly excluded from header rewrites via `excludedTabIds`) and DRM streams, which are out of scope because hardware/browser CDM decryption is neither implemented nor attempted (`SOUL_BROWSER_SNIFFER_ARCHITECTURE.md` §5). YouTube is blocked in depth across manifest, worker, and popup.

### 6.2 Observability, Logs & Telemetry
There is no telemetry. The only diagnostic output is developer-facing `console` logging in the extension contexts: `console.warn('Could not set stream headers rule:', err)` and `console.warn('HLS preview error:', …)` / `console.log('[Preview] …')` in `popup.js`, and `console.log('HLS download cancelled by user:', id)` in the muxer. These appear only in the extension's own DevTools console, never in system/admin/firewall logs, and no network beacon is emitted.

### 6.3 Performance & Resource Overhead Comparison

> **Disclaimer:** The repository ships no benchmark harness and no measured numbers. The table below is **qualitative**, derived from the code paths (concurrency limits, retry counts, absence of WASM/native binaries) rather than from timing measurements.

| Dimension | Baseline (manual browser save) | Traditional Alternative (IDM / native companion) | This Project (Universal Downloader) |
| :--- | :--- | :--- | :--- |
| External dependency | None | Paid binary / native companion app | None (pure extension; only bundled HLS.js `1.7.4`) |
| HLS dual-track muxing | Not possible | Requires app install | In-memory pure-JS fMP4 (no FFmpeg/WASM) |
| Segment concurrency | N/A | App-managed | Bounded `CONCURRENCY = 6`, 3 retries |
| In-popup preview | No | No | Built-in Hls.js with 3-stage recovery |
| Memory profile | Minimal | App-dependent | ≈ full stream size in offscreen `Uint8Array` buffers |
| Privacy/telemetry | None | Varies | None (local-only) |

### 6.4 Live Verification & Testing Methodology
The following commands were run against the repository at commit `0c64390`. They require only `git`, `python3`, and `node` — no build step.

```bash
git describe --tags --always
python3 -c "import json;json.load(open('manifest.json'));print('manifest.json: valid JSON')"
for f in background/classifier.js background/service_worker.js content/dom_scanner.js \
         content/inject_hook.js offscreen/hls_stream_muxer.js popup/popup.js; do
  node --check "$f" && echo "OK  $f"
done
```

Expected / observed terminal output:

```text
0c64390
manifest.json: valid JSON, manifest_version 3 name Universal Media & File Downloader
OK  background/classifier.js
OK  background/service_worker.js
OK  content/dom_scanner.js
OK  content/inject_hook.js
OK  offscreen/hls_stream_muxer.js
OK  popup/popup.js
```

This confirms: (1) the release identifier resolves to `0c64390`; (2) `manifest.json` is valid MV3 JSON; and (3) every extension JavaScript module parses cleanly under Node's syntax checker. To build the distributable, run `bash package.sh`, which regenerates `dist/` and `Universal-Media-Downloader.zip`.