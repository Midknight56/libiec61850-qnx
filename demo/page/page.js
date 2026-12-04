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
const faults = document.querySelector("#faults tbody");
const breakerCounts = document.querySelector("#breaker-counts");
const [opens, duplicates] = breakerCounts.querySelectorAll("strong");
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
    const shownLine = breakerState === "Open" ? "Isolated" : lineState;
    show(line, shownLine);
    line.dataset.state = shownLine;
    breaker.dataset.state = breakerState;
    const recent = valid.slice(-100);
    const rows = document.createDocumentFragment();
    for (const event of recent) {
        addRow(rows, [event.sequence, `${event.time_ms} ms`, labels.get(event.kind),
            `${event.current_a} A`], event.kind);
    }
    events.replaceChildren(rows);
    const summary = recent.length ? `Showing ${recent.length} of ${valid.length} events` :
        "No complete events yet";
    show(count, skipped ? `${summary}. Skipped ${skipped} invalid records.` : summary);
    renderFaults(valid);
}

function addRow(rows, values, kind) {
    const row = rows.appendChild(document.createElement("tr"));
    if (kind)
        row.dataset.kind = kind;
    for (const value of values)
        row.insertCell().textContent = value;
}

function elapsed(start, end) {
    return end >= start ? `${end - start} ms` : "—";
}

function renderFaults(records) {
    const bySequence = new Map();
    for (const event of records) {
        if (event.kind === "pickup")
            bySequence.set(event.sequence, {});
        const fault = bySequence.get(event.sequence);
        if (fault && event.kind !== "reset")
            fault[event.kind] = event.time_ms;
    }
    const rows = document.createDocumentFragment();
    for (const [sequence, fault] of [...bySequence].slice(-100)) {
        const latest = fault.breaker_open !== undefined ? "Breaker open" :
            fault.trip !== undefined ? "Trip" : "Pickup";
        addRow(rows, [sequence, latest, elapsed(fault.pickup, fault.trip),
            elapsed(fault.trip, fault.breaker_open)], Object.keys(fault).pop());
    }
    faults.replaceChildren(rows);
    document.getElementById("fault-empty").hidden = bySequence.size > 0;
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

async function refreshBreakerCounts() {
    try {
        const log = await fetchText("/breaker-log");
        const totals = /^Breaker stopped: (\d+) open, (\d+) duplicate trip frames\r?\n$/m.exec(log);
        if (totals) {
            show(opens, totals[1]);
            show(duplicates, totals[2]);
            breakerCounts.hidden = false;
            return;
        }
    } catch (error) {
        // A lab without a breaker log has no totals to display.
    }
    breakerCounts.hidden = true;
}

async function refresh() {
    await Promise.all([
        refreshEvents(),
        refreshSettings("/settings", "accepted", "No accepted settings yet"),
        refreshSettings("/settings-result", "settings-result", "No proposal checked yet"),
        refreshBreakerCounts(),
    ]);
    setTimeout(refresh, 750);
}

refresh();
