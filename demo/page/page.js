"use strict";

const labels = new Map([
    ["pickup", "Pickup"],
    ["trip", "Trip"],
    ["reset", "Reset"],
    ["breaker_open", "Breaker open"],
]);
const events = document.querySelector("#events tbody");
const connection = document.querySelector("#connection");
const count = document.querySelector("#event-count");
const breaker = document.querySelector("#breaker strong");
const line = document.querySelector("#line strong");
let lastLog;

function show(element, message) {
    if (element.textContent !== message)
        element.textContent = message;
}

function readEvents(log) {
    const lines = log.split("\n");
    lines.pop();
    const valid = [];
    let skipped = 0;
    for (const record of lines) {
        try {
            const event = JSON.parse(record);
            if (labels.has(event?.kind) &&
                Number.isSafeInteger(event.sequence) && event.sequence >= 0 &&
                Number.isSafeInteger(event.time_ms) && event.time_ms >= 0 &&
                Number.isFinite(event.current_a) && event.current_a >= 0) {
                valid.push(event);
                continue;
            }
        } catch (error) {
            if (!(error instanceof SyntaxError))
                throw error;
        }
        skipped++;
    }
    return {valid, skipped};
}

function render(log) {
    const {valid, skipped} = readEvents(log);
    let breakerState = "Closed";
    let lineState = "Monitoring";
    for (const event of valid) {
        switch (event.kind) {
            case "pickup":
                lineState = "Pickup";
                break;
            case "trip":
                lineState = "Trip sent";
                break;
            case "reset":
                lineState = "Monitoring";
                break;
            case "breaker_open":
                breakerState = "Open";
                break;
        }
    }
    show(breaker, breakerState);
    show(line, breakerState === "Open" ? "Isolated" : lineState);
    breaker.dataset.state = breakerState;
    const recent = valid.slice(-100);
    const rows = document.createDocumentFragment();
    for (const event of recent) {
        const row = rows.appendChild(document.createElement("tr"));
        for (const value of [event.sequence, `${event.time_ms} ms`, labels.get(event.kind),
            `${event.current_a} A`]) {
            row.insertCell().textContent = value;
        }
    }
    events.replaceChildren(rows);
    const summary = recent.length ? `Showing ${recent.length} of ${valid.length} events` :
        "No complete events yet";
    show(count, skipped ? `${summary}. Skipped ${skipped} invalid records.` : summary);
}

async function fetchText(path) {
    const response = await fetch(path, {cache: "no-store", signal: AbortSignal.timeout(3000)});
    if (!response.ok)
        throw new Error(`${response.status}`);
    return response.text();
}

async function refreshEvents() {
    try {
        const log = await fetchText("/events");
        if (log !== lastLog) {
            render(log);
            lastLog = log;
        }
        show(connection, "Live relay log");
    } catch (error) {
        show(connection, lastLog === undefined ? "Waiting for the relay log" :
            "Relay log unavailable. Showing the last records.");
    }
}

async function refreshSettings(path, id, missing) {
    const element = document.getElementById(id);
    try {
        show(element, await fetchText(path));
    } catch (error) {
        if (error.message === "404")
            show(element, missing);
    }
}

async function refresh() {
    await Promise.all([
        refreshEvents(),
        refreshSettings("/settings", "accepted", "No accepted settings yet"),
        refreshSettings("/settings-result", "settings-result", "No proposal checked yet"),
    ]);
    setTimeout(refresh, 750);
}

refresh();
