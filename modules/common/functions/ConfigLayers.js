.pragma library

// Pure helpers for the layered config system. Objects merge recursively;
// arrays are replaced wholesale. No QML dependencies so Node can test them.

function deepMerge(system, user) {
    const result = JSON.parse(JSON.stringify(system ?? {}));
    const mergeInto = (target, source) => {
        for (const key of Object.keys(source ?? {})) {
            const value = source[key];
            const old = target[key];
            if (value !== null && typeof value === "object" && !Array.isArray(value)
                && old !== null && typeof old === "object" && !Array.isArray(old)) {
                mergeInto(old, value);
            } else {
                target[key] = value;
            }
        }
    };
    mergeInto(result, user ?? {});
    return result;
}

function diffFromSystem(system, current, runtimeDefaults) {
    const diff = {};
    const walk = (base, cur, out) => {
        for (const key of Object.keys(cur ?? {})) {
            const old = base ? base[key] : undefined;
            const value = cur[key];
            // @runtime: defaults are typed QML values resolved on this machine,
            // not committed literals. The resolved value itself must never be
            // frozen into the user file as a stale machine-specific override,
            // but a value the user chose instead of the resolved default is a
            // real customization and must persist — skipping it unconditionally
            // silently dropped e.g. custom screenshot/recording paths on the
            // next shell reload. Callers pass runtimeDefaults (marker -> the
            // value resolved on this machine) so only the untouched default
            // compares equal and is omitted.
            if (typeof old === "string" && old.startsWith("@runtime:")) {
                const resolved = runtimeDefaults ? runtimeDefaults[old] : undefined;
                if (resolved === undefined
                    || JSON.stringify(resolved) === JSON.stringify(value)) continue;
                out[key] = value;
                continue;
            }
            if (JSON.stringify(old) === JSON.stringify(value)) continue;
            if (old !== null && value !== null
                && typeof old === "object" && typeof value === "object"
                && !Array.isArray(old) && !Array.isArray(value)) {
                const child = {};
                walk(old, value, child);
                if (Object.keys(child).length > 0) out[key] = child;
            } else {
                out[key] = value;
            }
        }
    };
    walk(system ?? {}, current ?? {}, diff);
    return diff;
}

// JsonAdapter/JsonObject instances serialize an `objectName` field; strip it
// before diffing or saving so QML metadata never reaches the user file.
function stripMeta(value) {
    if (value === null || typeof value !== "object") return value;
    if (Array.isArray(value)) return value.map(stripMeta);
    const out = {};
    for (const key of Object.keys(value)) {
        if (key === "objectName") continue;
        out[key] = stripMeta(value[key]);
    }
    return out;
}

function deepEqual(a, b) {
    if (a === b) return true;
    if (a === null || b === null || typeof a !== "object" || typeof b !== "object")
        return false;
    if (Array.isArray(a) !== Array.isArray(b)) return false;
    if (Array.isArray(a)) {
        if (a.length !== b.length) return false;
        for (let i = 0; i < a.length; ++i)
            if (!deepEqual(a[i], b[i])) return false;
        return true;
    }
    const keysA = Object.keys(a).filter(k => k !== "objectName");
    const keysB = Object.keys(b).filter(k => k !== "objectName");
    if (keysA.length !== keysB.length) return false;
    for (const key of keysA) {
        if (!(key in b)) return false;
        if (!deepEqual(a[key], b[key])) return false;
    }
    return true;
}

function hasPath(tree, path) {
    let node = tree;
    for (const part of String(path ?? "").split(".")) {
        if (part === "" || node === null || typeof node !== "object" || !(part in node))
            return false;
        node = node[part];
    }
    return true;
}
