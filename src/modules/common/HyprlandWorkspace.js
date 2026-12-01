.pragma library

// Configured slots can be opened on any output until Hyprland assigns them.
function items(configured, live, outputName) {
  const owners = new Map();
  for (const workspace of live) {
    if (workspace.id > 0)
      owners.set(workspace.id, workspace.monitor?.name || "");
  }

  const result = configured.map(slot => {
    const output = owners.get(slot.id) || "";
    owners.delete(slot.id);
    return Object.assign({}, slot, { output });
  });
  let x = Math.max(-1, ...configured.map(slot => slot.x)) + 1;
  for (const id of Array.from(owners.keys()).sort((a, b) => a - b))
    result.push({ id, label: String(id), x: x++, y: 0, output: owners.get(id) });
  return outputName ? result.filter(slot => !slot.output || slot.output === outputName) : result;
}
