function escapeXML(value) {
  return String(value)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function palette(themeName) {
  if (themeName === "dark") {
    return {
      background: "#0d1117",
      nodeFill: "#161b22",
      text: "#e6edf3",
      stroke: "#8b949e",
      mutedStroke: "#6e7681"
    };
  }
  return {
    background: "#ffffff",
    nodeFill: "#f6f8fa",
    text: "#24292f",
    stroke: "#57606a",
    mutedStroke: "#8c959f"
  };
}

function renderLegacyDiagram(kind, source, themeName) {
  if (kind === "flowchart") {
    return renderFlowchart(source, themeName);
  }
  if (kind === "sequence") {
    return renderSequence(source, themeName);
  }
  throw new Error("Unsupported legacy diagram kind: " + kind);
}

function renderFlowchart(source, themeName) {
  const colors = palette(themeName);
  const nodes = {};
  const edges = [];
  const nodePattern = /^\s*([A-Za-z0-9_]+)\s*=>\s*[A-Za-z0-9_]+(?:\([^)]*\))?\s*:\s*(.+)$/;
  const edgePattern = /([A-Za-z0-9_]+)(?:\([^)]*\))?\s*->\s*([A-Za-z0-9_]+)/g;
  for (const line of String(source).split(/\r?\n/)) {
    const nodeMatch = nodePattern.exec(line);
    if (nodeMatch) {
      nodes[nodeMatch[1]] = { id: nodeMatch[1], label: nodeMatch[2].trim() || nodeMatch[1] };
    }
    if (line.includes("->")) {
      edgePattern.lastIndex = 0;
      let edgeMatch;
      while ((edgeMatch = edgePattern.exec(line))) {
        edges.push({ from: edgeMatch[1], to: edgeMatch[2] });
      }
    }
  }
  const orderedIds = [];
  for (const edge of edges) {
    if (!orderedIds.includes(edge.from)) orderedIds.push(edge.from);
    if (!orderedIds.includes(edge.to)) orderedIds.push(edge.to);
  }
  for (const id of Object.keys(nodes).sort()) {
    if (!orderedIds.includes(id)) orderedIds.push(id);
  }
  if (orderedIds.length === 0) {
    throw new Error("No flowchart nodes found.");
  }

  const width = 520;
  const height = Math.max(160, 70 + orderedIds.length * 92);
  const x = 130;
  const yStart = 34;
  const boxWidth = 260;
  const boxHeight = 54;
  const positions = {};
  let svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${width} ${height}" role="graphics-document document" aria-roledescription="flowchart">`;
  svg += `<defs><marker id="arrow-flow" markerWidth="10" markerHeight="8" refX="9" refY="4" orient="auto"><path d="M0,0 L10,4 L0,8 Z" fill="${colors.stroke}"/></marker></defs>`;
  svg += `<rect x="0" y="0" width="${width}" height="${height}" rx="14" fill="${colors.background}"/>`;
  orderedIds.forEach((id, index) => {
    const node = nodes[id] || { id, label: id };
    const y = yStart + index * 92;
    positions[id] = { x, y };
    svg += `<rect x="${x}" y="${y}" width="${boxWidth}" height="${boxHeight}" rx="10" fill="${colors.nodeFill}" stroke="${colors.stroke}" stroke-width="1.5"/>`;
    svg += `<text x="${x + boxWidth / 2}" y="${y + 34}" text-anchor="middle" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="15" fill="${colors.text}">${escapeXML(node.label)}</text>`;
  });
  for (const edge of edges) {
    const from = positions[edge.from];
    const to = positions[edge.to];
    if (!from || !to) continue;
    const startX = from.x + boxWidth / 2;
    const startY = from.y + boxHeight;
    const endX = to.x + boxWidth / 2;
    const endY = to.y;
    svg += `<path d="M${startX},${startY} C${startX},${startY + 28} ${endX},${endY - 28} ${endX},${endY}" fill="none" stroke="${colors.stroke}" stroke-width="1.5" marker-end="url(#arrow-flow)"/>`;
  }
  svg += "</svg>";
  return svg;
}

function renderSequence(source, themeName) {
  const colors = palette(themeName);
  const messagePattern = /^\s*([A-Za-z0-9_ .-]+?)\s*(-{1,2}>)\s*([A-Za-z0-9_ .-]+?)\s*:\s*(.+)$/;
  const messages = [];
  const participants = [];
  for (const line of String(source).split(/\r?\n/)) {
    const match = messagePattern.exec(line);
    if (!match) continue;
    const message = {
      from: match[1].trim(),
      dashed: match[2] === "-->",
      to: match[3].trim(),
      label: match[4].trim()
    };
    messages.push(message);
    if (!participants.includes(message.from)) participants.push(message.from);
    if (!participants.includes(message.to)) participants.push(message.to);
  }
  if (participants.length === 0) {
    throw new Error("No sequence messages found.");
  }

  const width = Math.max(360, 120 + participants.length * 160);
  const height = Math.max(180, 92 + messages.length * 72);
  const xByParticipant = {};
  let svg = `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 ${width} ${height}" role="graphics-document document" aria-roledescription="sequence">`;
  svg += `<defs><marker id="arrow-sequence" markerWidth="10" markerHeight="8" refX="9" refY="4" orient="auto"><path d="M0,0 L10,4 L0,8 Z" fill="${colors.stroke}"/></marker></defs>`;
  svg += `<rect x="0" y="0" width="${width}" height="${height}" rx="14" fill="${colors.background}"/>`;
  participants.forEach((participant, index) => {
    const x = 80 + index * 160;
    xByParticipant[participant] = x;
    svg += `<rect x="${x - 54}" y="24" width="108" height="34" rx="8" fill="${colors.nodeFill}" stroke="${colors.stroke}" stroke-width="1.2"/>`;
    svg += `<text x="${x}" y="46" text-anchor="middle" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="13" fill="${colors.text}">${escapeXML(participant)}</text>`;
    svg += `<line x1="${x}" y1="58" x2="${x}" y2="${height - 28}" stroke="${colors.mutedStroke}" stroke-dasharray="5 5"/>`;
  });
  messages.forEach((message, index) => {
    const fromX = xByParticipant[message.from];
    const toX = xByParticipant[message.to];
    if (fromX == null || toX == null) return;
    const y = 96 + index * 72;
    const dash = message.dashed ? ` stroke-dasharray="5 4"` : "";
    svg += `<line x1="${fromX}" y1="${y}" x2="${toX}" y2="${y}" stroke="${colors.stroke}" stroke-width="1.5"${dash} marker-end="url(#arrow-sequence)"/>`;
    svg += `<text x="${(fromX + toX) / 2}" y="${y - 10}" text-anchor="middle" font-family="-apple-system, BlinkMacSystemFont, sans-serif" font-size="13" fill="${colors.text}">${escapeXML(message.label)}</text>`;
  });
  svg += "</svg>";
  return svg;
}
