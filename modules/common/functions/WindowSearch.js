.pragma library

function normalizeQuery(text) {
    return String(text ?? "").trim().toLowerCase();
}

function matches(entry, query) {
    const queryText = normalizeQuery(query);
    if (queryText === "")
        return true;
    const app = String(entry?.windowData?.class ?? "").toLowerCase();
    const title = String(entry?.windowData?.title ?? "").toLowerCase();
    return app.includes(queryText) || title.includes(queryText);
}

function filterEntries(entries, query) {
    const list = entries ?? [];
    const queryText = normalizeQuery(query);
    if (queryText === "")
        return list;
    const appMatches = [];
    const titleMatches = [];
    for (const entry of list) {
        const app = String(entry?.windowData?.class ?? "").toLowerCase();
        const title = String(entry?.windowData?.title ?? "").toLowerCase();
        if (app.includes(queryText))
            appMatches.push(entry);
        else if (title.includes(queryText))
            titleMatches.push(entry);
    }
    return appMatches.concat(titleMatches);
}
