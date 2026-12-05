const { readFileSync, writeFileSync } = require("node:fs");
const { join, resolve } = require("node:path");

const rootDir = resolve(__dirname, "..");
const template = readFileSync(join(__dirname, "templates", "rsvp.html"), "utf8");
const formUrls = {
  Client: "https://forms.gle/c5XzTrH3ZTwPKhzm8",
  Guest: "https://forms.gle/GbJDyXDd4uQSsbTC8",
  Partner: "https://forms.gle/8cCJYV822HpSr7Vf9",
};
const imageUrl = "https://assets.ppc-toda.com/PPCTODA.jpg";
const description = "Confirm your attendance with PPC TODA.";
const metadataPattern = /<!-- Page metadata -->[\s\S]*?<!-- End page metadata -->/;
const formUrlPlaceholder = "{{ formUrl }}";
const ctaLabelPlaceholder = "{{ ctaLabel }}";

if (
  !metadataPattern.test(template) ||
  !template.includes(formUrlPlaceholder) ||
  !template.includes(ctaLabelPlaceholder)
) {
  throw new Error("Expected page metadata and CTA placeholders in scripts/templates/rsvp.html");
}

for (const [audience, formUrl] of Object.entries(formUrls)) {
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

  const page = template
    .replace(metadataPattern, metadata)
    .replace(formUrlPlaceholder, formUrl)
    .replace(ctaLabelPlaceholder, `Confirm ${audience} Attendance`);

  for (const directory of ["web", "build/web"]) {
    writeFileSync(
      join(rootDir, directory, `${route}.html`),
      `<!-- Generated from scripts/templates/rsvp.html by scripts/generate-rsvp-pages.cjs. -->\n${page}`,
    );
  }
}
