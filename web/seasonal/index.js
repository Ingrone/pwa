import { holidaysAt, untilNextBoundary } from "./calendar.js";
import { themes } from "./themes.js";

const asset = (path) => new URL(path, import.meta.url).href;
const palette = ["ink", "paper", "wash", "foil"];

function makeScene(ids) {
  const primary = themes[ids[0]];
  const scene = document.createElement("div");
  scene.className = "season-scene";
  scene.setAttribute("aria-hidden", "true");

  const engraving = document.createElement("div");
  engraving.className = "season-engraving";
  engraving.dataset.pattern = primary.pattern;
  scene.append(engraving);

  const illustrations = document.createElement("div");
  illustrations.className = "season-illustrations";
  for (const id of ids) {
    const image = document.createElement("img");
    image.alt = "";
    image.decoding = "async";
    image.draggable = false;
    image.dataset.motion = themes[id].motion;
    image.src = asset("art/" + id + ".webp");
    illustrations.append(image);
  }
  scene.append(illustrations);

  const details = document.createElement("div");
  details.className = "season-details";
  details.dataset.shape = primary.detail;
  for (let i = 0; i < 6; i++) details.append(document.createElement("i"));
  scene.append(details);
  return scene;
}

function decorate(hero) {
  const title = hero.querySelector(".hero-title");
  if (!title) return;
  const preview = new URLSearchParams(location.search).get("holiday");
  const pinned = Object.keys(themes).includes(preview) ? [preview] : null;
  let selection = "";
  let scene, caption, timer;

  function refresh() {
    clearTimeout(timer);
    const now = new Date();
    const ids = pinned ?? holidaysAt(now);
    const key = ids.join(" ");
    if (key !== selection) {
      scene?.remove();
      caption?.remove();
      selection = key;
      if (ids.length) {
        const theme = themes[ids[0]];
        hero.dataset.holidays = key;
        for (const color of palette) {
          hero.style.setProperty("--season-" + color, theme[color]);
        }
        scene = makeScene(ids);
        caption = document.createElement("p");
        caption.className = "season-caption";
        caption.textContent = ids.map((id) => themes[id].name).join(" · ");
        hero.prepend(scene);
        title.before(caption);
      } else {
        delete hero.dataset.holidays;
        for (const color of palette) hero.style.removeProperty("--season-" + color);
      }
    }
    if (!pinned && !document.hidden) timer = setTimeout(refresh, untilNextBoundary(now));
  }
  refresh();
  document.addEventListener("visibilitychange", refresh);
  window.addEventListener("pageshow", refresh);
}

const hero = document.querySelector(".hero-section");
if (hero) {
  const stylesheet = document.createElement("link");
  stylesheet.rel = "stylesheet";
  stylesheet.href = asset("scene.css");
  stylesheet.addEventListener("load", () => decorate(hero), { once: true });
  document.head.append(stylesheet);
}
