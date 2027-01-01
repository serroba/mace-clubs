#!/usr/bin/env node
// How much memory the app has left at its peak, per device.
//
// This is the measurement whose absence let the app ship broken. It grew past
// the Instinct 2's 96KB in v0.13.4 and crashed inside getInitialView() before
// drawing a frame - on 11.94% of installs, for four months, through a green
// pipeline and a 1-star review, because nothing in the repo measured this. The
// build sweep proved 120 devices compile; compiling says nothing about whether
// a watch can hold what it compiled.
//
// Reads the MEMPROBE lines that MaceClubsApp prints under the `memoryProbe`
// annotation, which only monkey.probe.jungle compiles in.
//
//     node --experimental-strip-types tools/memory-headroom.ts instinct2 fenix5
//
// Exits non-zero on measured low headroom, explicit out-of-memory or an
// incomplete measurement. A missing MEMPROBE line is not itself evidence
// that the watch ran out of memory.

import { spawn, spawnSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

import { manifestDevices, readMemoryLimits } from "./reduced-devices.ts";
import { resolve as resolveTool } from "./resolve-tool.ts";

const REPO_ROOT = join(dirname(fileURLToPath(import.meta.url)), "..");

/**
 * Below this, a watch is about to fail the way the Instinct 2 did.
 *
 * Measured, not chosen. #189 read the peak on instinct2 at 2,064 free bytes,
 * with the app running a full workout there - so a floor anywhere above that
 * would have been red on main the day it landed, and a gate red on main is a
 * gate someone deletes in a fortnight. 1KB sits under what the tightest watch
 * was known to survive on.
 *
 * That measurement is now history rather than the current state: dropping the
 * launcher icon in the same pull request took instinct2 to 4,832
 * (memory-baselines.json, which is written by --record and is where today's
 * numbers live). The floor stays where it is, because what it has to be below
 * is the tightest figure the app has ever been shown to work at, not the
 * roomiest.
 */
export const CRITICAL_FREE_BYTES = 1024;

/**
 * Below this, a watch is worth watching but is not failing.
 *
 * A tripwire in the gap between working and dead, and nothing currently trips
 * it: every device in memory-baselines.json is above it, the tightest at
 * 4,832 bytes. That is the intended state, not a sign the tier is broken - it
 * fires when a device falls into the band between the 1KB floor and here,
 * which is the state the app was in before #189 gave those watches 2.4KB back.
 *
 * The number moved from 12KB with the measurement it describes. 12KB was a
 * first-screen figure, and against the peak every 96KB device was under it -
 * five devices warning on every run is a warning nobody reads.
 *
 * Reported rather than enforced. The point is that the number exists at all:
 * nothing in the repo measured it, so the app crossed this line in v0.13.4
 * and nobody could see it happen until a 1-star review four months later.
 */
export const COMFORTABLE_FREE_BYTES = 4 * 1024;

/** Long enough for a cold simulator to load an app and print two lines. */
const LAUNCH_TIMEOUT_MS = 45_000;

const OUT_OF_MEMORY = "ran out of memory during the memory probe";
const SIMULATOR_UNREACHABLE = "the simulator was not reachable";

/**
 * The tier worth checking on every pull request.
 *
 * Headroom is a property of the device's own limit, and the manifest splits
 * sharply. At the peak, from memory-baselines.json: the five 96KB watches
 * have about 4.8KB, the 128KB tier 21-47KB, and fenix7 - the one 1MB device
 * recorded - 702KB. A fenix cannot plausibly fail this check, so checking one
 * per pull request buys nothing and costs the minutes that make people skip
 * it.
 *
 * The nightly run covers all 120 - that is what catches this assumption
 * being wrong.
 */
export const AT_RISK_LIMIT_BYTES = 128 * 1024;

/** Where each device's last recorded headroom lives. */
const BASELINE_PATH = join(REPO_ROOT, "tools", "memory-baselines.json");

/**
 * A drop worth saying something about.
 *
 * Not zero. Headroom moves a little with any change and a check that
 * complains about every feature is one people stop reading. This is the size
 * of drop that would have made v0.13.4 visible on the pull request that
 * caused it: the Instinct 2 lost about 2.6KB there and nobody saw it for four
 * months.
 */
export const NOTABLE_DROP_BYTES = 2 * 1024;

/**
 * Below this a difference is not reported at all.
 *
 * Run-to-run noise, measured by running the same build repeatedly - see
 * docs/e2e-testing.md. A threshold under this would report the simulator
 * rather than the change.
 */
export const REPORT_FLOOR_BYTES = 128;

/** A drop worth warning about, as a share of what the device has. */
export const DROP_FRACTION = 0.1;

export interface Reading {
    readonly device: string;
    /** Free bytes once the view and its delegate exist, or null if the app
     * never got that far. */
    readonly freeAtReady: number | null;
    /** Free bytes with the settings menu built on top of that - the most the
     * app is known to hold at once. Null for a build whose probe predates
     * this stage, or when the probe did not complete. See headroom(). */
    readonly freeAtPeak: number | null;
    readonly totalMemory: number | null;
    readonly failure: string | null;
}

/** The MEMPROBE line for one stage, as the app prints it. */
export function parseProbe(output: string, stage: string): { total: number; used: number; free: number } | null {
    const pattern = new RegExp(`MEMPROBE ${stage} total=(\\d+) used=(\\d+) free=(\\d+)`);
    const match = pattern.exec(output);
    if (match?.[1] === undefined || match[2] === undefined || match[3] === undefined) {
        return null;
    }
    return { total: Number(match[1]), used: Number(match[2]), free: Number(match[3]) };
}

/** A streaming chunk can end halfway through the final number. Wait for println's newline. */
export function hasCompletePeakLine(output: string): boolean {
    return /MEMPROBE peak total=\d+ used=\d+ free=\d+\r?\n/.test(output);
}

/**
 * The number that decides whether a watch can run this app.
 *
 * A caveat that belongs next to the number: this measures the *probe* build,
 * which carries the probe. It is not the .prg that ships, so a regression
 * that lands only in code the probe build compiles differently will not
 * show up here - #188's own 208 bytes were exactly that, an empty helper in
 * the shipped build which the probe build never had. What this catches is a
 * change to shared code, which is nearly all of them, and it is why the
 * per-device e2e suite stays the thing that actually opens the menu.
 *
 * The peak where there is one, because the first screen is not where the app
 * runs out. #188's 208-byte regression started fine on descentg1, instinct2
 * and instinct2x and died opening settings; measured on instinct2 at the time,
 * the first screen left 7,296 bytes and the settings menu 2,064. A check
 * reading only the first screen is reading the wrong number by a factor of
 * three.
 */
export function headroom(reading: Reading): number | null {
    return reading.freeAtPeak ?? reading.freeAtReady;
}

/** What the run said, in the words a reader can act on. */
export function describe(reading: Reading): string {
    const kb = (bytes: number): string => `${String(Math.round(bytes / 1024))}KB`;
    if (reading.failure !== null) {
        return `${reading.device}: ${reading.failure}`;
    }
    if (reading.freeAtReady === null) {
        return `${reading.device}: no first-screen MEMPROBE reading`;
    }
    const total = reading.totalMemory === null ? "" : ` of ${kb(reading.totalMemory)}`;
    const first = `${reading.device}: ${kb(reading.freeAtReady)} free${total} once the first screen exists`;
    if (reading.freeAtPeak === null) {
        return `${first}; no settings-peak MEMPROBE reading`;
    }
    // Bytes rather than KB for the peak: this is the tight one, and "2KB"
    // would hide the difference between 2,000 bytes and 2,800 - which on
    // these watches is most of the margin.
    return `${first}, ${String(reading.freeAtPeak)} bytes with the settings menu on top`;
}

/**
 * The run did not establish a verdict about the app's memory. An incomplete
 * report can be a real app crash, but it is not evidence of a capacity problem.
 *
 * Worth its own verdict because the first nightly over all 120 devices
 * reported five watches as "cannot hold the app" when the simulator had died
 * ten devices earlier. A check that reports a measurement failure as a
 * product failure is telling exactly the kind of lie this one exists to
 * prevent, and it fails the build either way - not measured must never read
 * as fine.
 */
export function couldNotMeasure(reading: Reading): boolean {
    if (reading.failure !== null) {
        return reading.failure !== OUT_OF_MEMORY;
    }
    // A partial reading below the floor is still evidence of insufficient
    // headroom. Otherwise both stages must report before we can pass the
    // current probe build: ready alone says nothing about the settings peak.
    const free = headroom(reading);
    return (
        (reading.freeAtReady === null || reading.freeAtPeak === null) &&
        (free === null || free >= CRITICAL_FREE_BYTES)
    );
}

/** A positive memory failure: an explicit OOM or a reading below the floor. */
export function isCritical(reading: Reading): boolean {
    if (couldNotMeasure(reading)) {
        return false;
    }
    const free = headroom(reading);
    return reading.failure !== null || free === null || free < CRITICAL_FREE_BYTES;
}

/** The recorded headroom per device, empty when nothing has been recorded. */
export function loadBaselines(): Map<string, number> {
    if (!existsSync(BASELINE_PATH)) {
        return new Map();
    }
    const parsed: unknown = JSON.parse(readFileSync(BASELINE_PATH, "utf8"));
    const baselines = new Map<string, number>();
    if (typeof parsed !== "object" || parsed === null) {
        return baselines;
    }
    for (const [device, free] of Object.entries(parsed as Record<string, unknown>)) {
        if (typeof free === "number") {
            baselines.set(device, free);
        }
    }
    return baselines;
}

/** How this reading compares with what was recorded, in words. */
export function compareWithBaseline(reading: Reading, baseline: number | undefined): string | null {
    const free = headroom(reading);
    if (couldNotMeasure(reading) || baseline === undefined || free === null) {
        return null;
    }
    const delta = free - baseline;
    if (Math.abs(delta) < REPORT_FLOOR_BYTES) {
        return null;
    }
    const size = `${String(Math.abs(delta))} bytes`;
    return delta < 0 ? `${size} less than recorded` : `${size} more than recorded`;
}

/**
 * How big a drop has to be before it is worth a warning, for this baseline.
 *
 * A flat 2KB was calibrated against the first-screen number, where the
 * devices have 7-30KB. Against the peak it is useless: instinct2 peaks at
 * about 2,064 free bytes, so a flat 2KB drop can never fire on the device
 * that most needs it - the app would already be dead. A proportion of what
 * the device actually has is the same question asked at the right scale.
 *
 * The floor is not arbitrary either: the same build measured four times
 * running gave the same number to the byte, so anything above the noise is
 * a real change.
 */
export function notableDropBytes(baseline: number): number {
    return Math.max(REPORT_FLOOR_BYTES, Math.min(NOTABLE_DROP_BYTES, Math.round(baseline * DROP_FRACTION)));
}

export function isNotableDrop(reading: Reading, baseline: number | undefined): boolean {
    const free = headroom(reading);
    if (couldNotMeasure(reading) || baseline === undefined || free === null) {
        return false;
    }
    return baseline - free >= notableDropBytes(baseline);
}

/** Working, but with less room than anything else on the shelf. */
export function isTight(reading: Reading): boolean {
    const free = headroom(reading);
    return !couldNotMeasure(reading) && !isCritical(reading) && free !== null && free < COMFORTABLE_FREE_BYTES;
}

/** Stops a simulator that is running but not answering, so ensureSimulator()
 * starts a fresh one rather than finding the broken one and returning. */
function killSimulator(): void {
    for (const pattern of ["ConnectIQ.app/Contents/MacOS/simulator", "bin/simulator"]) {
        spawnSync("pkill", ["-9", "-f", pattern]);
    }
    spawnSync("sleep", ["2"]);
}

/**
 * A simulator, started if there is not one already.
 *
 * monkeydo does not start one and does not say so clearly when there is
 * none - it prints "Unable to connect to simulator" and exits, which reads
 * like the app failing. Starting it here is what makes this a single command
 * rather than a thing you have to set up first.
 */
function ensureSimulator(): void {
    if (spawnSync("pgrep", ["-f", "ConnectIQ.app/Contents/MacOS/simulator"]).status === 0) {
        return;
    }
    if (spawnSync("pgrep", ["-f", "bin/simulator"]).status === 0) {
        return;
    }
    if (process.platform === "linux") {
        // The CI container has no display, and the simulator will not start
        // without one - the same Xvfb the e2e suite brings up, for the same
        // reason. `simulator` rather than `connectiq` here: the launcher
        // script is macOS-only.
        //
        // Mirrors platform-linux.ts's startSimulator(), because the first
        // version of this did not and reported "the simulator was not
        // reachable" for all twenty devices while looking like a check. Two
        // things it got wrong: `simulator` was spelled as a bare command
        // rather than resolved out of the SDK, and there was no window
        // manager. Keep this in step with that one.
        process.env["DISPLAY"] ??= ":1";
        if (spawnSync("pgrep", ["-f", `Xvfb ${process.env["DISPLAY"]}`]).status !== 0) {
            spawn("Xvfb", [process.env["DISPLAY"], "-screen", "0", "1400x1400x24"], {
                detached: true,
                stdio: "ignore",
            }).unref();
            spawnSync("sleep", ["3"]);
        }
        if (spawnSync("pgrep", ["-f", "openbox"]).status !== 0) {
            spawn("openbox", [], { detached: true, stdio: "ignore", env: process.env }).unref();
        }
        const simulatorBin = resolveTool("simulator", homedir(), process.env["PATH"] ?? "");
        spawn(simulatorBin, [], { detached: true, stdio: "ignore", env: process.env }).unref();
        spawnSync("sleep", ["12"]);
        return;
    }
    const connectiq = resolveTool("connectiq", homedir(), process.env["PATH"] ?? "");
    spawn(connectiq, [], { detached: true, stdio: "ignore" }).unref();
    // The simulator takes a while to be ready for a connection, and monkeydo
    // will not queue one - the same wait tester.sh takes, doubled, because
    // this runs once for a whole batch rather than per device.
    spawnSync("sleep", ["12"]);
}

/**
 * One device: build with the probe in, run it, read what it printed.
 *
 * Stops as soon as the app has printed the complete peak reading. monkeydo
 * stays attached for as long as the app runs, so waiting for it to exit costs
 * a timeout per device. Killing it after the peak line
 * is what makes checking every device we claim to support affordable.
 */
async function measure(
    device: string,
    monkeyc: string,
    monkeydo: string,
    key: string,
    outDir: string,
): Promise<Reading> {
    const prg = join(outDir, `${device}.prg`);
    const build = spawnSync(
        monkeyc,
        ["-f", join(REPO_ROOT, "monkey.probe.jungle"), "-d", device, "-o", prg, "-y", key, "-l", "3"],
        { cwd: REPO_ROOT, encoding: "utf8" },
    );
    if (build.status !== 0) {
        const detail = build.error?.message ?? build.stderr.trim();
        return { device, freeAtReady: null, freeAtPeak: null, totalMemory: null, failure: `did not build: ${detail}` };
    }

    const output = await new Promise<string>((resolve) => {
        // Its own process group: monkeydo is a wrapper script whose real
        // work is a JVM child, and killing only the wrapper leaves that JVM
        // alive holding the pipes - which across 120 devices is 120 orphaned
        // JVMs, and is what kept this process alive for 1h42m after it had
        // already printed its results.
        const child = spawn(monkeydo, [prg, device], { cwd: REPO_ROOT, detached: true });
        let seen = "";
        let done = false;
        const finish = (): void => {
            if (done) {
                return;
            }
            done = true;
            clearTimeout(timer);
            const pid = child.pid;
            if (pid !== undefined) {
                try {
                    process.kill(-pid, "SIGKILL");
                } catch {
                    child.kill("SIGKILL");
                }
            }
            resolve(seen);
        };
        const timer = setTimeout(finish, LAUNCH_TIMEOUT_MS);
        const read = (chunk: Buffer): void => {
            seen += chunk.toString("utf8");
            // Everything worth knowing is decided by one of these three.
            if (hasCompletePeakLine(seen) || /Out Of Memory|Unable to connect/i.test(seen)) {
                finish();
            }
        };
        child.stdout.on("data", read);
        child.stderr.on("data", read);
        child.on("error", (error) => {
            seen += `\nmonkeydo error: ${error.message}`;
            finish();
        });
        // exit can precede the final buffered stdout data; close drains it.
        child.on("close", finish);
    });

    if (/Unable to connect/i.test(output)) {
        return { device, freeAtReady: null, freeAtPeak: null, totalMemory: null, failure: SIMULATOR_UNREACHABLE };
    }
    if (/Out Of Memory/i.test(output)) {
        return { device, freeAtReady: null, freeAtPeak: null, totalMemory: null, failure: OUT_OF_MEMORY };
    }
    const ready = parseProbe(output, "ready");
    const entry = parseProbe(output, "entry");
    const peak = parseProbe(output, "peak");
    if (ready === null || peak === null) {
        // Keep the last bit of simulator output in the job log. No probe
        // line alone cannot explain whether startup or the simulator failed.
        const tail = output.trim().slice(-500);
        console.warn(`${device}: incomplete probe output: ${tail === "" ? "(empty)" : tail}`);
    }
    return {
        device,
        freeAtReady: ready?.free ?? null,
        freeAtPeak: peak?.free ?? null,
        totalMemory: ready?.total ?? entry?.total ?? null,
        failure: null,
    };
}

/**
 * Only an inconclusive launch is retryable. Never retry a positive memory
 * failure (which could otherwise be hidden by a healthy second run), nor a
 * failed compiler invocation, which restarting the simulator cannot fix.
 */
export function shouldRetry(reading: Reading): boolean {
    return couldNotMeasure(reading) && (reading.failure === null || reading.failure === SIMULATOR_UNREACHABLE);
}

/** Keep the initial failure visible and allow at most one fresh simulator. */
export async function measureWithRetry(
    measureOnce: () => Promise<Reading>,
    restart: () => void,
    warn: (message: string) => void,
): Promise<Reading> {
    const first = await measureOnce();
    if (!shouldRetry(first)) {
        return first;
    }
    warn(`::warning::${describe(first)}; restarting the simulator and retrying once`);
    restart();
    return measureOnce();
}

/** The annotation must explain what the check established, not guess why it failed. */
export function failureDiagnostic(reading: Reading): string | null {
    if (isCritical(reading)) {
        const detail =
            reading.failure ?? `only ${String(headroom(reading))} bytes free (floor ${String(CRITICAL_FREE_BYTES)})`;
        return (
            `::error::${reading.device} has a memory failure: ${detail}. Investigate before changing the reduced build; ` +
            "see tools/reduced-devices.ts."
        );
    }
    if (couldNotMeasure(reading)) {
        return (
            `::error::${describe(reading)}. Headroom was not established. Investigate or rerun; ` +
            "a missing measurement must not pass, and does not establish that a device cannot hold the app."
        );
    }
    return null;
}

/**
 * Every manifest device at or below `limit`, in manifest order, and how many
 * of them the answer is actually known for.
 *
 * A device with no SDK files here has no readable memory limit, and the
 * filter cannot include it. That is fine in the CI container, which has all
 * 120; it is not fine in silence. Run locally against an SDK with one device
 * installed, the first version of this selected that one device, measured it
 * and printed "every device can hold the app" - a sentence about twenty
 * watches that had looked at one. `checked` is what makes that visible.
 */
export function atRiskSelection(limit: number, devicesDir: string): { devices: string[]; checked: number; total: number } {
    const devices = manifestDevices(readFileSync(join(REPO_ROOT, "manifest.xml"), "utf8"));
    const limits = readMemoryLimits(devicesDir, devices);
    return {
        devices: devices.filter((device) => (limits.get(device) ?? Infinity) <= limit),
        checked: limits.size,
        total: devices.length,
    };
}

async function main(): Promise<void> {
    const args = process.argv.slice(2);
    const record = args.includes("--record");
    const devicesDir =
        args.find((arg) => arg.startsWith("--devices-dir="))?.split("=")[1] ??
        join(homedir(), ".Garmin", "ConnectIQ", "Devices");
    const named = args.filter((arg) => !arg.startsWith("--"));
    let devices: string[];
    if (args.includes("--at-risk")) {
        const selection = atRiskSelection(AT_RISK_LIMIT_BYTES, devicesDir);
        devices = selection.devices;
        console.log(
            `${String(selection.devices.length)} device(s) at or below ` +
                `${String(AT_RISK_LIMIT_BYTES / 1024)}KB, from ${String(selection.checked)} of ` +
                `${String(selection.total)} manifest devices with SDK files under ${devicesDir}`,
        );
        if (selection.checked < selection.total) {
            console.warn(
                `::warning::${String(selection.total - selection.checked)} manifest device(s) have no SDK ` +
                    "files here, so their memory limit could not be read and they were not measured. " +
                    "Install them in the SDK manager, or run this where they are present - CI's container has all of them.",
            );
        }
    } else if (args.includes("--all")) {
        devices = manifestDevices(readFileSync(join(REPO_ROOT, "manifest.xml"), "utf8"));
    } else {
        devices = named;
    }
    if (devices.length === 0) {
        console.error("usage: memory-headroom.ts [--at-risk|--all|<device>...] [--record]");
        process.exitCode = 1;
        return;
    }
    const monkeyc = resolveTool("monkeyc", homedir(), process.env["PATH"] ?? "");
    const monkeydo = resolveTool("monkeydo", homedir(), process.env["PATH"] ?? "");
    const key = join(REPO_ROOT, "developer_key.der");
    if (!existsSync(key)) {
        console.error("developer_key.der is missing - run make build once to create it");
        process.exitCode = 1;
        return;
    }
    const outDir = join(REPO_ROOT, "bin", "memory-headroom");
    mkdirSync(outDir, { recursive: true });
    ensureSimulator();

    const readings: Reading[] = [];
    for (const device of devices) {
        const reading = await measureWithRetry(
            async () => measure(device, monkeyc, monkeydo, key, outDir),
            () => {
                killSimulator();
                ensureSimulator();
            },
            (message) => {
                console.warn(message);
            },
        );
        readings.push(reading);
    }
    const baselines = loadBaselines();
    for (const reading of readings) {
        const drift = compareWithBaseline(reading, baselines.get(reading.device));
        console.log(drift === null ? describe(reading) : `${describe(reading)} (${drift})`);
    }

    const failures = readings.map(failureDiagnostic).filter((message) => message !== null);
    if (record && failures.length === 0) {
        // Every device keeps its recorded figure and this run's devices
        // replace theirs, then the whole thing is written in device order -
        // sorted once, at the end, so the file's diff shows what changed
        // rather than what moved.
        const updated = new Map(baselines);
        for (const reading of readings) {
            const free = headroom(reading);
            if (free !== null) {
                updated.set(reading.device, free);
            }
        }
        const sorted: Record<string, number> = {};
        for (const device of [...updated.keys()].sort((a, b) => a.localeCompare(b))) {
            sorted[device] = updated.get(device) ?? 0;
        }
        writeFileSync(BASELINE_PATH, `${JSON.stringify(sorted, null, 2)}\n`);
        console.log(`\nrecorded ${String(readings.length)} device(s) in tools/memory-baselines.json`);
        return;
    }

    for (const reading of readings) {
        if (isNotableDrop(reading, baselines.get(reading.device))) {
            const lost = (baselines.get(reading.device) ?? 0) - (headroom(reading) ?? 0);
            console.warn(
                `::warning::${reading.device} lost ${String(lost)} bytes of headroom in this change. ` +
                    "That is the size of drop that made the app stop starting on the Instinct 2, and it " +
                    "went unnoticed for four months. Re-record with `make memory-headroom-record` if it is " +
                    "the price of something worth having.",
            );
        }
    }
    for (const reading of readings.filter(isTight)) {
        console.warn(
            `::warning::${reading.device} is down to ${String(Math.round((headroom(reading) ?? 0) / 1024))}KB ` +
                "at its peak. It works, but there is not much room for the next thing added.",
        );
    }
    for (const message of failures) {
        console.error(message);
    }
    if (failures.length > 0) {
        process.exitCode = 1;
        return;
    }
    console.log(`\nall ${String(readings.length)} device(s) measured can hold the app`);
}

if (process.argv[1] !== undefined && import.meta.url.endsWith(process.argv[1].replace(/^.*\//, ""))) {
    await main();
    // Explicitly, rather than by running out of work. Xvfb, the window
    // manager and the simulator are all detached children, and node will sit
    // on those handles indefinitely once main() returns: the first version of
    // this printed every device's result and then hung for 1h42m, holding a
    // pull request open, until the run was cancelled by hand. A check that
    // hangs instead of reporting is worse than no check.
    process.exit(process.exitCode ?? 0);
}
