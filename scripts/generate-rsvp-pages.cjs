const { readFileSync, writeFileSync } = require("node:fs");
const { join, resolve } = require("node:path");

const rootDir = resolve(__dirname, "..");
const audiences = ["Client", "Guest", "Partner"];
const imageUrl = "https://assets.ppc-toda.com/PPCTODA.jpg";
const description = "Confirm your attendance with PPC TODA.";
const metadataPattern = /<!-- Page metadata -->[\s\S]*?<!-- End page metadata -->/;

for (const directory of ["web", "build/web"]) {
  const outputDir = join(rootDir, directory);
  const template = readFileSync(join(outputDir, "home.html"), "utf8").replaceAll("\r\n", "\n");

  if (!metadataPattern.test(template)) {
    throw new Error(`Could not find the page metadata block in ${directory}/home.html`);
  }

  for (const audience of audiences) {
    const route = `${audience.toLowerCase()}-rsvp`;
    const title = `PPC TODA ${audience} RSVP`;
    const url = `https://ppc-toda.com/${route}`;
    const metadata = [
      "<!-- Page metadata -->",
      `<title>${title}</title>`,
      `<meta name="description" content="${description}">`,
      `<meta property="og:title" content="${title}">`,
      `<meta property="og:description" content="${description}">`,
      `<meta property="og:image" content="${imageUrl}">`,
      `<meta property="og:image:secure_url" content="${imageUrl}">`,
      '<meta property="og:image:type" content="image/jpeg">',
      '<meta property="og:image:width" content="1200">',
      '<meta property="og:image:height" content="800">',
      '<meta property="og:image:alt" content="PPC TODA">',
      `<meta property="og:url" content="${url}">`,
      '<meta property="og:type" content="website">',
      '<meta name="twitter:card" content="summary_large_image">',
      `<meta name="twitter:title" content="${title}">`,
      `<meta name="twitter:description" content="${description}">`,
      `<meta name="twitter:image" content="${imageUrl}">`,
      '<meta name="twitter:image:alt" content="PPC TODA">',
      "<!-- End page metadata -->",
    ].join("\n  ");

    const page = template.replace(metadataPattern, metadata);
    writeFileSync(
      join(outputDir, `${route}.html`),
      `<!-- Generated from home.html by scripts/generate-rsvp-pages.cjs. -->\n${page}`,
    );
  }
}
