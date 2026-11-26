(() => {
    const readyLabel = 'Trackpad Edges video available';
    const stepSeconds = 0.8;
    const previewIntervalMs = 85;
    const videos = new Map();
    const roots = new WeakSet();
    let marker;
    let advertised;
    let ready = false;
    let scrub;
    let previewTimer;
    let releaseTimer;
    let updateTimer;

    function bestVideo() {
        let best;
        let score = 0;
        const fullscreen = document.fullscreenElement;
        for (const [video, area] of videos) {
            if (!video.isConnected || video.seekable.length === 0 || area < 2000) continue;
            const full = fullscreen === video || fullscreen?.contains(video);
            const current = area + (full ? 200_000_000 : 0) + (!video.paused && !video.ended ? 100_000_000 : 0);
            if (current > score) {
                best = video;
                score = current;
            }
        }
        return { video: best, score };
    }

    function publish() {
        updateTimer = undefined;
        const available = bestVideo().score > 0;
        if (available === advertised) return;
        advertised = available;
        chrome.runtime.sendMessage({ kind: 'presence' }).catch(report);
    }

    function schedulePublish() {
        if (updateTimer === undefined) updateTimer = setTimeout(publish, 45);
    }

    function report(error) {
        if (chrome.runtime.id) console.warn('Trackpad Edges Video', error);
    }

    const visibility = new IntersectionObserver(entries => {
        for (const { target, intersectionRect } of entries) {
            if (videos.has(target)) videos.set(target, intersectionRect.width * intersectionRect.height);
        }
        schedulePublish();
    }, { threshold: [0, 0.1, 0.5, 1] });

    const mediaEvents = ['loadedmetadata', 'loadeddata', 'progress', 'durationchange', 'emptied'];
    function addVideo(video) {
        if (videos.has(video)) return;
        videos.set(video, 0);
        visibility.observe(video);
        for (const event of mediaEvents) video.addEventListener(event, schedulePublish);
    }

    function scan(element) {
        if (element instanceof HTMLVideoElement) addVideo(element);
        if (element instanceof Element) {
            const shadow = element.shadowRoot ?? chrome.dom?.openOrClosedShadowRoot?.(element);
            if (shadow) watch(shadow);
        }
        for (const child of element.children) scan(child);
    }

    const mutations = new MutationObserver(records => {
        let removed = false;
        for (const record of records) {
            if (record.removedNodes.length) removed = true;
            for (const node of record.addedNodes) {
                if (node instanceof Element) scan(node);
            }
        }
        if (!removed) return;
        for (const video of videos.keys()) {
            if (video.isConnected) continue;
            visibility.unobserve(video);
            for (const event of mediaEvents) video.removeEventListener(event, schedulePublish);
            videos.delete(video);
        }
        schedulePublish();
    });

    function watch(root) {
        if (roots.has(root)) return;
        roots.add(root);
        mutations.observe(root, { childList: true, subtree: true });
        scan(root);
    }

    function updateMarker() {
        if (!ready || document.hidden) {
            marker?.remove();
            return;
        }
        if (!document.body || marker?.parentNode === document.body) return;
        if (!marker) {
            marker = document.createElement('span');
            marker.setAttribute('role', 'img');
            marker.setAttribute('aria-label', readyLabel);
            marker.style.cssText = 'position:fixed!important;top:1px!important;left:1px!important;width:1px!important;height:1px!important;overflow:hidden!important;clip-path:inset(50%)!important;pointer-events:none!important';
        }
        document.body.prepend(marker);
    }

    function nearestSeekable(video, target) {
        const ranges = video.seekable;
        let nearest = video.currentTime;
        let distance = Infinity;
        for (let index = 0; index < ranges.length; index++) {
            const point = Math.max(ranges.start(index), Math.min(ranges.end(index), target));
            const difference = Math.abs(point - target);
            if (difference < distance) {
                nearest = point;
                distance = difference;
            }
        }
        return nearest;
    }

    function showPreview() {
        previewTimer = undefined;
        const { video, target } = scrub;
        if (!video.isConnected || target === scrub.applied) return;
        video.currentTime = target;
        scrub.applied = target;
        scrub.lastPreview = performance.now();
    }

    function finish() {
        if (!scrub) return;
        clearTimeout(previewTimer);
        clearTimeout(releaseTimer);
        const { video, resume } = scrub;
        showPreview();
        scrub = undefined;
        if (resume && video.isConnected && video.currentTime < video.duration) {
            video.play().catch(report);
        }
    }

    function move(direction) {
        if (!scrub?.video.isConnected) finish();
        if (!scrub) {
            const { video } = bestVideo();
            if (!video) return false;
            scrub = { video, target: video.currentTime, applied: video.currentTime, resume: !video.paused, lastPreview: -Infinity };
            if (scrub.resume) video.pause();
        }
        scrub.target = nearestSeekable(scrub.video, scrub.target + direction * stepSeconds);
        if (previewTimer === undefined) {
            const wait = previewIntervalMs - (performance.now() - scrub.lastPreview);
            if (wait <= 0) showPreview();
            else previewTimer = setTimeout(showPreview, wait);
        }
        clearTimeout(releaseTimer);
        releaseTimer = setTimeout(finish, 900);
        return true;
    }

    chrome.runtime.onMessage.addListener((message, _sender, reply) => {
        if (message.kind === 'probe') reply(bestVideo().score);
        else if (message.kind === 'ready') {
            ready = message.value;
            updateMarker();
        }
        else if (message.kind === 'gesture') {
            if (message.direction === 0) finish();
            else reply(move(message.direction));
        }
    });

    window.addEventListener('keydown', event => {
        if (!event.isTrusted || !event.ctrlKey || event.altKey || event.metaKey || event.shiftKey) return;
        const direction = { F17: -1, F18: 1, F19: 0 }[event.key];
        if (direction === undefined) return;
        if (window === top && !ready) return;
        event.preventDefault();
        event.stopImmediatePropagation();
        chrome.runtime.sendMessage({ kind: 'input', direction }).catch(report);
    }, true);
    document.addEventListener('visibilitychange', () => {
        if (document.hidden) finish();
        else schedulePublish();
        updateMarker();
    });
    document.addEventListener('DOMContentLoaded', updateMarker, { once: true });
    window.addEventListener('pagehide', finish);
    window.addEventListener('pageshow', () => chrome.runtime.sendMessage({ kind: 'presence' }).catch(report));
    watch(document);
})();
