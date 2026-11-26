const assert = require('node:assert/strict');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');
const { chromium } = require('playwright');

const label = 'Trackpad Edges video available';
const html = (body = '') => `<!doctype html><body>${body}</body>`;
const marker = `[aria-label="${label}"]`;
const root = path.resolve(__dirname, '..');
const videoFile = fs.readFileSync(path.join(root, 'build', 'preview.webm'));

async function main() {
    const server = http.createServer((req, res) => {
        if (req.url === '/preview.webm') {
            const match = /^bytes=(\d+)-(\d*)$/.exec(req.headers.range ?? '');
            const start = match ? Number(match[1]) : 0;
            const end = match?.[2] ? Number(match[2]) : videoFile.length - 1;
            const headers = { 'Content-Type': 'video/webm', 'Accept-Ranges': 'bytes', 'Content-Length': end - start + 1 };
            if (match) headers['Content-Range'] = `bytes ${start}-${end}/${videoFile.length}`;
            res.writeHead(match ? 206 : 200, headers);
            res.end(videoFile.subarray(start, end + 1));
            return;
        }
        const video = `<video src="/preview.webm" width="480" height="270" preload="auto" muted controls></video>
            <p id="state">Loading preview</p><script>
            const player = document.querySelector('video');
            const status = document.querySelector('#state');
            setInterval(() => {
                status.textContent = 'Preview state: ' + player.currentTime.toFixed(2) + ' seconds, ' + (player.paused ? 'paused' : 'playing');
            }, 100);
            </script>`;
        const embed = `<iframe src="http://localhost:${server.address().port}/video" width="530" height="330" allowfullscreen></iframe>`;
        res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
        res.end(html(req.url === '/video' ? video : req.url === '/embed' ? embed : '<main>Ordinary page</main>'));
    });
    await new Promise(resolve => server.listen(0, resolve));
    const base = `http://127.0.0.1:${server.address().port}`;
    const extension = path.join(root, 'extension');
    const context = await chromium.launchPersistentContext('', {
        channel: 'chromium',
        args: [`--disable-extensions-except=${extension}`, `--load-extension=${extension}`, '--mute-audio'],
    });
    try {
        const page = context.pages()[0];
        page.on('pageerror', error => console.error(error));
        page.on('console', message => {
            if (message.type() === 'warning' || message.type() === 'error') console.error(message.text());
        });
        const cdp = await context.newCDPSession(page);
        const key = async number => {
            const event = { key: `F${number}`, code: `F${number}`, windowsVirtualKeyCode: 111 + number, modifiers: 2 };
            await cdp.send('Input.dispatchKeyEvent', { ...event, type: 'rawKeyDown' });
            await cdp.send('Input.dispatchKeyEvent', { ...event, type: 'keyUp' });
        };
        await page.goto(base);
        assert.equal(await page.locator(marker).count(), 0);
        await key(18);
        assert.equal(await page.locator(marker).count(), 0);

        await page.evaluate(() => {
            const host = document.createElement('div');
            const root = host.attachShadow({ mode: 'closed' });
            root.innerHTML = '<video src="/preview.webm" width="480" height="270" preload="auto" muted></video>';
            document.body.append(host);
            window.previewVideo = root.querySelector('video');
        });
        await page.locator(marker).waitFor({ state: 'attached' });
        const { nodes } = await cdp.send('Accessibility.getFullAXTree');
        const available = nodes.find(node => node.name?.value === label && !node.ignored);
        assert.ok(available, 'Chromium exposes the readiness marker to accessibility');
        let parent = nodes.find(node => node.nodeId === available.parentId);
        while (parent.ignored) parent = nodes.find(node => node.nodeId === parent.parentId);
        assert.equal(parent.role.value, 'RootWebArea');
        await verifyScrub(key, page);
        await page.evaluate(() => window.previewVideo.getRootNode().host.remove());
        await page.locator(marker).waitFor({ state: 'detached' });

        await page.goto(base + '/embed');
        await page.locator(marker).waitFor({ state: 'attached' });
        const frame = page.frames().find(item => item !== page.mainFrame());
        await frame.evaluate(() => { window.previewVideo = document.querySelector('video'); });
        await page.locator('main, body').first().click({ position: { x: 580, y: 30 } });
        await verifyScrub(key, frame);
        await frame.evaluate(() => { window.previewVideo.tabIndex = 0; window.previewVideo.focus(); });
        await verifyScrub(key, frame);
        console.log('Passed: no-video page, delayed closed shadow root, AX marker, cross-origin iframe with top and frame focus, decoded preview in both directions, play-state restoration');
    } finally {
        await context.close();
        server.close();
    }
}

async function verifyScrub(key, frame) {
    async function state() {
        return await frame.evaluate(() => {
            const video = window.previewVideo;
            return {
                time: video.currentTime, paused: video.paused, rendered: window.lastPreviewFrame,
                seekable: [...Array(video.seekable.length).keys()].map(i => [video.seekable.start(i), video.seekable.end(i)]),
            };
        });
    }

    await frame.evaluate(async () => {
        const video = window.previewVideo;
        const seeked = new Promise(resolve => video.addEventListener('seeked', resolve, { once: true }));
        video.currentTime = 12;
        await seeked;
        window.lastPreviewFrame = 0;
        if (!window.trackPreviewFrame) {
            window.trackPreviewFrame = (_now, frame) => {
                window.lastPreviewFrame = frame.mediaTime;
                video.requestVideoFrameCallback(window.trackPreviewFrame);
            };
            video.requestVideoFrameCallback(window.trackPreviewFrame);
        }
        await video.play();
    });
    await frame.waitForFunction(() => window.lastPreviewFrame >= 11.9);
    const start = (await state()).time;
    for (let count = 0; count < 4; count++) await key(18);
    await frame.waitForTimeout(170);
    const right = await state();
    assert.ok(right.paused && right.time >= start + 2.5 && right.rendered >= start + 2.5, JSON.stringify({ start, right }));
    for (let count = 0; count < 2; count++) await key(17);
    await frame.waitForTimeout(170);
    const left = await state();
    assert.ok(left.paused && left.time < right.time - 1 && left.rendered < right.rendered - 1, JSON.stringify({ right, left }));
    await key(19);
    await frame.waitForFunction(() => !window.previewVideo.paused);
    await frame.evaluate(() => window.previewVideo.pause());
    await key(18);
    await key(19);
    await frame.waitForFunction(time => window.previewVideo.currentTime >= time + 0.7, left.time);
    assert.equal((await state()).paused, true);
}

main().catch(error => { console.error(error); process.exit(1); });
