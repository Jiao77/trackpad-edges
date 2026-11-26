const refreshes = new Map();
const gestures = new Map();
const queues = new Map();

async function send(tab, frame, message) {
    try {
        return await chrome.tabs.sendMessage(tab, message, { frameId: frame });
    } catch (error) {
        // 隐私受限的嵌入页和刚离开的文档没有接收端。
        if (/Receiving end does not exist|No frame with id|No tab with id|message port closed/i.test(error.message)) return undefined;
        throw error;
    }
}

async function selectFrame(tab) {
    const frames = await chrome.webNavigation.getAllFrames({ tabId: tab });
    const scores = await Promise.all((frames ?? []).map(async ({ frameId }) => ({
        frameId,
        score: await send(tab, frameId, { kind: 'probe' }),
    })));
    const selected = scores.filter(candidate => candidate.score > 0).sort((a, b) => b.score - a.score)[0];
    return selected?.frameId;
}

function refresh(tab) {
    if (refreshes.has(tab)) return;
    refreshes.set(tab, setTimeout(async () => {
        refreshes.delete(tab);
        try {
            const target = await selectFrame(tab);
            await send(tab, 0, { kind: 'ready', value: target !== undefined });
        } catch (error) {
            console.warn('Trackpad Edges Video', error);
        }
    }, 60));
}

async function handleGesture(tab, direction) {
    const now = Date.now();
    const active = gestures.get(tab);
    if (direction === 0) {
        gestures.delete(tab);
        if (active) await send(tab, active.frame, { kind: 'gesture', direction });
        return;
    }
    const frame = active && now - active.time < 900 ? active.frame : await selectFrame(tab);
    if (frame === undefined) return;
    const moved = await send(tab, frame, { kind: 'gesture', direction });
    if (moved) gestures.set(tab, { frame, time: now });
    else gestures.delete(tab);
}

chrome.runtime.onMessage.addListener((message, sender, reply) => {
    const tab = sender.tab?.id;
    if (tab === undefined) return;
    if (message.kind === 'presence') {
        refresh(tab);
        return;
    }
    if (message.kind !== 'input' || ![-1, 0, 1].includes(message.direction)) return;
    const previous = queues.get(tab) ?? Promise.resolve();
    const next = previous.then(() => handleGesture(tab, message.direction)).then(
        () => reply(null),
        error => {
            console.warn('Trackpad Edges Video', error);
            reply(null);
        },
    );
    queues.set(tab, next);
    next.finally(() => { if (queues.get(tab) === next) queues.delete(tab); });
    return true;
});

chrome.webNavigation.onCommitted.addListener(({ tabId, frameId }) => {
    if (frameId === 0) gestures.delete(tabId);
    else refresh(tabId);
});
chrome.tabs.onRemoved.addListener(tab => {
    gestures.delete(tab);
    clearTimeout(refreshes.get(tab));
    refreshes.delete(tab);
});
