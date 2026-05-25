import mermaid from "mermaid";

type MermaidTheme = "default" | "dark";

type MermaidRenderPayload = {
  svg: string;
  width: number;
  height: number;
  pngDataURL: string;
};

type MermaidRendererAPI = {
  render: (source: string, themeName?: MermaidTheme, scale?: number) => Promise<MermaidRenderPayload>;
};

declare global {
  interface Window {
    mermaidRenderer?: MermaidRendererAPI;
  }
}

const renderHost = document.getElementById("render-host");

if (!renderHost) {
  throw new Error("Missing Mermaid render host.");
}

let renderRevision = 0;

const configureMermaid = (themeName: MermaidTheme) => {
  mermaid.initialize({
    startOnLoad: false,
    securityLevel: "strict",
    theme: themeName === "dark" ? "dark" : "default"
  });
};

const numericAttribute = (element: SVGSVGElement, name: string): number | null => {
  const raw = element.getAttribute(name);
  if (!raw) {
    return null;
  }
  const match = raw.match(/[-+]?[0-9]*\.?[0-9]+/);
  if (!match) {
    return null;
  }
  const value = Number(match[0]);
  return Number.isFinite(value) && value > 0 ? value : null;
};

const sizeForSVG = (svgElement: SVGSVGElement) => {
  const viewBox = svgElement.viewBox.baseVal;
  const width = viewBox && viewBox.width > 0
    ? viewBox.width
    : numericAttribute(svgElement, "width") ?? 640;
  const height = viewBox && viewBox.height > 0
    ? viewBox.height
    : numericAttribute(svgElement, "height") ?? 360;

  return {
    width: Math.max(1, Math.min(4096, Math.ceil(width))),
    height: Math.max(1, Math.min(4096, Math.ceil(height)))
  };
};

const svgToPNGDataURL = (svg: string, width: number, height: number, scale: number): Promise<string> => {
  const normalizedScale = Math.max(1, Math.min(4, scale || 1));
  const canvas = document.createElement("canvas");
  canvas.width = Math.max(1, Math.ceil(width * normalizedScale));
  canvas.height = Math.max(1, Math.ceil(height * normalizedScale));

  const context = canvas.getContext("2d");
  if (!context) {
    throw new Error("Canvas rendering is unavailable.");
  }

  context.scale(normalizedScale, normalizedScale);
  context.clearRect(0, 0, width, height);

  return new Promise((resolve, reject) => {
    const image = new Image();
    image.onload = () => {
      context.drawImage(image, 0, 0, width, height);
      resolve(canvas.toDataURL("image/png"));
    };
    image.onerror = () => reject(new Error("Unable to rasterize Mermaid SVG."));
    image.src = `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
  });
};

configureMermaid("default");

window.mermaidRenderer = {
  async render(source: string, themeName: MermaidTheme = "default", scale: number = 2) {
    renderRevision += 1;
    const diagramID = `inchnote-mermaid-${Date.now()}-${renderRevision}`;

    configureMermaid(themeName);
    renderHost.replaceChildren();

    const { svg } = await mermaid.render(diagramID, source, renderHost);
    renderHost.innerHTML = svg;

    const svgElement = renderHost.querySelector("svg");
    if (!svgElement) {
      throw new Error("Mermaid did not produce an SVG element.");
    }

    const { width, height } = sizeForSVG(svgElement);
    const pngDataURL = await svgToPNGDataURL(svg, width, height, scale);
    renderHost.replaceChildren();

    return { svg, width, height, pngDataURL };
  }
};
