.pragma library

function normalize(value) {
  return String(value || "").toLowerCase();
}

function desktopEntryFileId(app) {
  const id = String(app?.id || "");
  // Quickshell derives DesktopEntry.id from completeBaseName(), which removes
  // exactly the final .desktop suffix. Restore that suffix unconditionally so
  // IDs such as org.telegram.desktop map back to org.telegram.desktop.desktop.
  return id.length > 0 ? id + ".desktop" : "";
}

function usageRecord(record) {
  const count = Number(record?.launchCount);
  const lastLaunch = Number(record?.lastLaunch);
  return {
    launchCount: Number.isFinite(count) && count > 0 ? count : 0,
    lastLaunch: Number.isFinite(lastLaunch) && lastLaunch > 0 ? lastLaunch : 0
  };
}

function recordUsage(history, entryId, nowSeconds) {
  const id = String(entryId || "");
  if (id.length === 0)
    return Object.assign({}, history || {});

  const next = Object.assign({}, history || {});
  const current = usageRecord(next[id]);
  const requestedTime = Number(nowSeconds);
  next[id] = {
    launchCount: current.launchCount + 1,
    lastLaunch: Number.isFinite(requestedTime) && requestedTime > 0
      ? requestedTime
      : current.lastLaunch
  };
  return next;
}

function mergeUsageHistory(history, additions) {
  const merged = Object.assign({}, history || {});
  for (const entryId of Object.keys(additions || {})) {
    const current = usageRecord(merged[entryId]);
    const addition = usageRecord(additions[entryId]);
    merged[entryId] = {
      launchCount: current.launchCount + addition.launchCount,
      lastLaunch: Math.max(current.lastLaunch, addition.lastLaunch)
    };
  }
  return merged;
}

function execTokens(value) {
  const matches = String(value || "").match(/(?:[^\s"']+|"[^"]*"|'[^']*')+/g) || [];
  return matches.map(function(token) {
    if (token.length >= 2
        && ((token[0] === '"' && token[token.length - 1] === '"')
            || (token[0] === "'" && token[token.length - 1] === "'")))
      return token.slice(1, -1);
    return token;
  });
}

function executableName(value) {
  const tokens = execTokens(value);
  if (tokens.length === 0)
    return "";

  let index = 0;
  const first = normalize(tokens[0]).split("/").pop();
  if (first === "env") {
    index++;
    while (index < tokens.length) {
      const token = tokens[index];
      if (token === "-u" || token === "--unset") {
        index += 2;
        continue;
      }
      if (token.startsWith("--unset=")
          || token.startsWith("-")
          || /^[A-Za-z_][A-Za-z0-9_]*=/.test(token)) {
        index++;
        continue;
      }
      break;
    }
  }

  if (index >= tokens.length)
    return "";
  return normalize(tokens[index]).split("/").pop().replace(/\.desktop$/, "");
}

function appTechnicalIdentity(app) {
  return {
    startup: normalize(app?.startupClass),
    id: normalize(app?.id),
    exec: executableName(app?.execString)
  };
}

function windowClasses(win) {
  return [normalize(win?.class), normalize(win?.initialClass)].filter(function(cls, index, values) {
    return cls.length > 0 && values.indexOf(cls) === index;
  });
}

function technicalIdentityScore(identity, classes) {
  if (identity.startup.length > 0 && classes.includes(identity.startup))
    return 600;
  if (identity.id.length > 0 && classes.includes(identity.id))
    return 580;
  if (identity.exec.length > 0 && classes.includes(identity.exec))
    return 560;
  return -1;
}

function appWindowTechnicalIdentityScore(app, win) {
  return win ? technicalIdentityScore(appTechnicalIdentity(app), windowClasses(win)) : -1;
}

function appWindowManageableTechnicalIdentityScore(app, win) {
  // Hyprland may hide swallowed clients or clients removed from the active
  // layout tree. They retain their identity but are unsafe move/focus targets.
  if (!win || win.hidden)
    return -1;
  return appWindowTechnicalIdentityScore(app, win);
}

function appWindowIdentityScore(app, win) {
  // Titles are presentation and search text, not application identity. Using
  // them here makes a browser tab or a stale transient window impersonate an
  // unrelated desktop entry and inflates the launcher's open-window count.
  return appWindowManageableTechnicalIdentityScore(app, win);
}

function manageableClients(clients) {
  // A QML var signal can deliver a Qt sequence rather than a JavaScript Array.
  // Normalize it before filtering so authoritative snapshots keep their clients.
  return Array.from(clients || []).filter(function(win) {
    return win
      && win.hidden !== true
      && win.mapped !== false
      && String(win.address || "").trim().length > 0;
  });
}

// Compile application identities once; focus and title changes only need two
// class lookups. Store original order to preserve equal-score tie breaking.
function applicationIdentityIndex(applications) {
  const index = Object.create(null);
  for (let order = 0; order < (applications || []).length; order++) {
    const app = applications[order];
    const identity = appTechnicalIdentity(app);
    for (const field of [{key: "startup", score: 600}, {key: "id", score: 580}, {key: "exec", score: 560}]) {
      const key = identity[field.key];
      if (!key)
        continue;
      const existing = index[key];
      if (!existing || field.score > existing.score)
        index[key] = { app: app, score: field.score, order: order };
    }
  }
  return index;
}

function applicationForWindow(index, win) {
  if (!win || win.hidden)
    return null;
  let best = null;
  for (const cls of windowClasses(win)) {
    const candidate = index[cls];
    if (candidate && (!best || candidate.score > best.score
        || (candidate.score === best.score && candidate.order < best.order)))
      best = candidate;
  }
  return best ? best.app : null;
}

function fuzzySubsequenceScore(query, target) {
  if (query.length < 2)
    return -1;

  let queryIndex = 0;
  let spread = 0;
  let firstMatch = -1;
  let lastMatch = -1;
  for (let i = 0; i < target.length && queryIndex < query.length; i++) {
    if (target[i] === query[queryIndex]) {
      if (firstMatch < 0)
        firstMatch = i;
      if (lastMatch >= 0)
        spread += i - lastMatch - 1;
      lastMatch = i;
      queryIndex++;
    }
  }

  if (queryIndex !== query.length)
    return -1;

  // Fuzzy matches should resemble a compact abbreviation, not letters spread
  // across an unrelated sentence or generated path.
  const span = lastMatch - firstMatch + 1;
  if (span > query.length * 3)
    return -1;

  return Math.max(0, 90 - spread - target.length * 0.15);
}

function fieldScore(query, target, exact, prefix, wordPrefix, contains, fuzzy) {
  if (target.length === 0)
    return -1;
  if (target === query)
    return exact;
  if (target.startsWith(query))
    return prefix;

  const first = target.indexOf(query);
  if (first >= 0) {
    // Check literal occurrences rather than splitting every field on every key.
    const separator = /[\s._:/-]/;
    if (!separator.test(query)) {
      for (let at = first; at >= 0; at = target.indexOf(query, at + 1)) {
        if (separator.test(target[at - 1]))
          return wordPrefix;
      }
    }
    return contains - Math.min(first, 99);
  }
  if (fuzzy < 0)
    return -1;
  const fuzzyResult = fuzzySubsequenceScore(query, target);
  return fuzzyResult < 0 ? -1 : fuzzy + fuzzyResult;
}

function appMatchScore(query, app) {
  if (query.length === 0)
    return 0;

  // Even a fuzzy name outranks every generic-name or technical match.
  let best = fieldScore(query, app.name, 7000, 6800, 6600, 6400, 6100);
  if (best >= 0) return best;
  best = fieldScore(query, app.genericName, 5900, 5700, 5500, 5300, 5000);
  if (best >= 0) return best;
  const identity = app.identity;
  best = Math.max(fieldScore(query, identity.id.trim(), 4900, 4700, 4500, 4300, -1),
    fieldScore(query, identity.startup.trim(), 4900, 4700, 4500, 4300, -1),
    fieldScore(query, identity.exec.trim(), 4800, 4600, 4400, 4200, -1));
  return best >= 0 ? best : fieldScore(query, app.comment, 3800, 3600, 3400, 3200, -1);
}

function windowMatchScore(query, win) {
  if (query.length === 0)
    return 0;

  let best = fieldScore(query, normalize(win?.title).trim(), 6900, 6700, 6500, 6300, 6000);
  best = Math.max(best, fieldScore(query, normalize(win?.initialTitle).trim(), 6800, 6600, 6400, 6200, 5900));
  return best;
}

function tabMatchScore(query, tab) {
  if (query.length === 0)
    return 0;

  let best = fieldScore(query, normalize(tab?.title).trim(), 6900, 6700, 6500, 6300, 6000);
  best = Math.max(best, fieldScore(query, normalize(tab?.group).trim(), 5900, 5700, 5500, 5300, 5000));
  // Hosts are technical identifiers: literal matching keeps fuzzy search from
  // manufacturing matches while still making an explicit port searchable.
  best = Math.max(best, fieldScore(query, normalize(tab?.host).trim(), 5600, 5400, 5200, 5000, -1));
  return best;
}

function prepareApplication(app) {
  return { entry: app, key: desktopEntryFileId(app), identity: appTechnicalIdentity(app),
    name: normalize(app?.name).trim(), genericName: normalize(app?.genericName).trim(),
    comment: normalize(app?.comment).trim() };
}

function prepareApplications(applications) {
  return (applications || []).map(prepareApplication);
}

// Identity depends on applications and clients, never on the typed query.
function indexWindows(preparedApps, clients) {
  const candidates = Object.create(null);
  const byApp = Object.create(null);
  const clientsByClass = Object.create(null);
  for (let order = 0; order < (clients || []).length; order++) {
    const win = clients[order];
    if (!win || win.hidden)
      continue;
    const classes = windowClasses(win);
    const prepared = { window: win, classes: classes, order: order };
    for (const cls of classes) {
      if (!clientsByClass[cls])
        clientsByClass[cls] = [];
      clientsByClass[cls].push(prepared);
    }
  }

  for (const application of preparedApps) {
    const app = application.entry;
    const identity = application.identity;
    const matched = [];
    byApp[application.key] = matched;
    const startupMatches = clientsByClass[identity.startup];
    const idMatches = identity.id === identity.startup ? null : clientsByClass[identity.id];
    const execMatches = identity.exec === identity.startup || identity.exec === identity.id
      ? null : clientsByClass[identity.exec];
    if (!startupMatches && !idMatches && !execMatches)
      continue;

    // A window can match multiple identity fields. Preserve client order and
    // app order so display ordering and equal-score ties stay stable.
    const groups = [startupMatches, idMatches, execMatches].filter(Boolean);
    let ordered = groups[0];
    if (groups.length > 1) {
      const unique = new Set(ordered);
      for (let group = 1; group < groups.length; group++) {
        for (const prepared of groups[group])
          unique.add(prepared);
      }
      ordered = Array.from(unique).sort(function(a, b) { return a.order - b.order; });
    }
    for (const prepared of ordered) {
      const win = prepared.window;
      const identityScore = technicalIdentityScore(identity, prepared.classes);
      matched.push(win);
      const address = String(win?.address || "");
      const key = address.length > 0
        ? address
        : [win?.class, win?.title, win?.workspace?.id].join("\u0000");
      const existing = candidates[key];
      if (!existing || identityScore > existing.identityScore)
        candidates[key] = { entry: app, application: application, window: win, identityScore: identityScore };
    }
  }

  for (const win of clients || []) {
    const address = String(win?.address || "");
    const key = address.length > 0
      ? address
      : [win?.class, win?.title, win?.workspace?.id].join("\u0000");
    if (candidates[key])
      continue;

    const windowClass = String(win?.class || win?.initialClass || "").trim();
    const entry = {
      id: "window-" + (windowClass || key),
      name: windowClass || String(win?.title || "Unknown application"),
      icon: "applications-other"
    };
    candidates[key] = {
      entry: entry, application: prepareApplication(entry), window: win,
      identityScore: -1
    };
  }

  return { byApp: byApp, focusCandidates: Object.keys(candidates).map(function(key) { return candidates[key]; }) };
}

function windowHistoryId(win) {
  const value = Number(win?.focusHistoryID);
  return Number.isFinite(value) ? value : 999999;
}

function isActiveWindow(win, activeWindow) {
  const address = String(win?.address || "");
  return address.length > 0 && address === String(activeWindow?.address || "");
}

function orderedWindows(windows, query, activeWindow) {
  // Ranking must not mutate the shared window index.
  return windows.slice().sort(function(a, b) {
    if (query.length > 0) {
      const scoreDelta = windowMatchScore(query, b) - windowMatchScore(query, a);
      if (scoreDelta !== 0)
        return scoreDelta;
    }

    if (isActiveWindow(a, activeWindow) !== isActiveWindow(b, activeWindow))
      return isActiveWindow(a, activeWindow) ? 1 : -1;
    return windowHistoryId(a) - windowHistoryId(b);
  });
}

function usageScore(entry, nowSeconds) {
  const { launchCount, lastLaunch } = usageRecord(entry);
  if (!launchCount || !lastLaunch)
    return 0;

  const ageSeconds = Math.max(0, nowSeconds - lastLaunch);
  const recency = 1200 * Math.exp(-ageSeconds / (14 * 86400));
  const frequency = Math.min(800, Math.log(launchCount + 1) / Math.LN2 * 150);
  return recency + frequency;
}

function launchEntries(apps, index, query, activeWindow, history, nowSeconds) {
  const result = [];
  for (const app of apps) {
    const score = appMatchScore(query, app);
    if (score < 0)
      continue;
    const windows = orderedWindows(index.byApp[app.key] || [], query, activeWindow);
    result.push({
      kind: "app",
      entry: app.entry,
      score: score,
      usageScore: usageScore(history[app.key], nowSeconds),
      windows: windows,
      windowCount: windows.length
    });
  }
  return result;
}

function focusEntries(index, query, tabsOnly, activeWindow, browser, browserEntry) {
  const result = [];
  if (!tabsOnly) {
    for (const candidate of index.focusCandidates) {
      const score = Math.max(appMatchScore(query, candidate.application), windowMatchScore(query, candidate.window));
      if (score < 0)
        continue;
      result.push({
        kind: "window",
        entry: candidate.entry,
        window: candidate.window,
        score: score,
        current: isActiveWindow(candidate.window, activeWindow),
        focusRecency: windowHistoryId(candidate.window)
      });
    }
  }

  if (browser?.connected && browser.session && (tabsOnly || query.length > 0)) {
    for (const tab of browser.tabs || []) {
      if (!tabsOnly && tab?.active)
        continue;
      const score = tabMatchScore(query, tab);
      if (score < 0)
        continue;
      const recency = Number(tab?.lastAccessed);
      result.push({
        kind: "tab",
        entry: browserEntry,
        tab: tab,
        browserSession: String(browser.session),
        score: score,
        current: Boolean(tab?.current),
        tabRecency: Number.isFinite(recency) ? recency : 0
      });
    }
  }
  return result;
}

function rank(result, mode) {
  return result.sort(function(a, b) {
    if (a.score !== b.score)
      return b.score - a.score;

    if (mode === "focus") {
      if (a.current !== b.current)
        return a.current ? 1 : -1;
      if (a.kind === "tab" && b.kind === "tab" && a.tabRecency !== b.tabRecency)
        return b.tabRecency - a.tabRecency;
      if (a.kind === "window" && b.kind === "window" && a.focusRecency !== b.focusRecency)
        return a.focusRecency - b.focusRecency;
      if (a.kind !== b.kind)
        return a.kind === "window" ? -1 : 1;
    } else if (a.usageScore !== b.usageScore) {
      return b.usageScore - a.usageScore;
    }

    return String(a.entry.name || "").localeCompare(String(b.entry.name || ""));
  });
}
