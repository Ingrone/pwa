import { lunisolarStarts, philippineSightings } from "./dates.js";

const HOUR = 3_600_000;
const DAY = 24 * HOUR;
// The landing page serves Puerto Princesa. All visitors see the same UTC+8 civil day.
const MANILA_OFFSET = 8 * HOUR;
const EVENING = 18 * HOUR;

function calendarReader(calendar) {
  const formatter = new Intl.DateTimeFormat("en-US", {
    calendar, timeZone: "UTC", year: "numeric",
    month: calendar === "hebrew" ? "long" : "numeric", day: "numeric",
  });
  // Some browsers silently substitute Gregorian for an unsupported calendar.
  if (formatter.resolvedOptions().calendar !== calendar) return () => ({});
  return (civilTime) => Object.fromEntries(
    formatter.formatToParts(civilTime).map(({ type, value }) => [type, value]),
  );
}

const chineseDate = calendarReader("chinese");
const hebrewDate = calendarReader("hebrew");
const hijriDate = calendarReader("islamic-umalqura");

function easterSunday(year) {
  // Gregorian computus (Meeus/Jones/Butcher). Return a UTC civil-date stamp.
  const goldenIndex = year % 19;
  const century = Math.floor(year / 100);
  const yearOfCentury = year % 100;
  const lunarCorrection = Math.floor((century - Math.floor((century + 8) / 25) + 1) / 3);
  const epact = (19 * goldenIndex + century - Math.floor(century / 4) - lunarCorrection + 15) % 30;
  const toSunday = (32 + 2 * (century % 4) + 2 * Math.floor(yearOfCentury / 4)
    - epact - yearOfCentury % 4) % 7;
  const correction = Math.floor((goldenIndex + 11 * epact + 22 * toSunday) / 451);
  return Date.UTC(year, 2, 22 + epact + toSunday - 7 * correction);
}

function inWindow(today, start, days) {
  return today >= start && today < start + days * DAY;
}

function isHanukkah(civilTime) {
  // The display day turns over at 18:00 Philippine time for the eight nights.
  const eveningDate = civilTime + DAY - EVENING;
  const { month, day } = hebrewDate(eveningDate);
  if (month === "Kislev") return Number(day) >= 25;
  if (month !== "Tevet" || Number(day) > 3) return false;
  // Kislev can have 29 or 30 days. Look back to determine the eighth day.
  return Number(hebrewDate(eveningDate - 8 * DAY).day) < 25;
}

export function holidaysAt(instant) {
  const civilTime = instant.getTime() + MANILA_OFFSET;
  const date = new Date(civilTime);
  const today = Math.floor(civilTime / DAY) * DAY;
  const year = date.getUTCFullYear();
  const month = date.getUTCMonth() + 1;
  const day = date.getUTCDate();
  const weekday = date.getUTCDay();
  const dates = lunisolarStarts[year];
  const [lunarNewYear, holi, midAutumn, diwali] = dates ?? [];
  const scheduled = (monthDay, length) => monthDay && inWindow(today, Date.parse(year + "-" + monthDay), length);
  const chinese = dates ? {} : chineseDate(today);
  const hijri = hijriDate(today);
  const sighting = philippineSightings[hijri.year];
  const active = [];

  // Short observances lead the palette. Every match still gets its own artwork.
  if (month === 2 && day === 14) active.push("valentines");
  if ((month === 10 && weekday === 1 && day >= 8 && day <= 14) ||
      (month === 11 && weekday === 4 && day >= 22 && day <= 28)) active.push("thanksgiving");
  if (scheduled(midAutumn, 1) || (chinese.month === "8" && chinese.day === "15")) active.push("mid-autumn");
  if (scheduled(lunarNewYear, 2) || (chinese.month === "1" && Number(chinese.day) <= 2)) active.push("lunar-new-year");
  if (scheduled(holi, 2)) active.push("holi");
  if ((month === 10 && day === 31) || (month === 11 && day <= 2)) active.push("halloween-undas");

  const fitr = sighting?.fitr ? inWindow(today, Date.parse(sighting.fitr), 3)
    : hijri.month === "10" && Number(hijri.day) <= 3;
  const adha = sighting?.adha ? inWindow(today, Date.parse(sighting.adha), 4)
    : hijri.month === "12" && Number(hijri.day) >= 10 && Number(hijri.day) <= 13;
  if (fitr) active.push("eid-al-fitr");
  if (adha) active.push("eid-al-adha");
  if (scheduled(diwali, 5)) active.push("diwali");
  if ((month === 12 && day === 31) || (month === 1 && day <= 6)) active.push("new-year");
  if (inWindow(today, easterSunday(year) - 7 * DAY, 8)) active.push("holy-week");
  if (isHanukkah(civilTime)) active.push("hanukkah");
  const fastingStarted = sighting?.ramadan ? today >= Date.parse(sighting.ramadan) : Number(hijri.month) >= 9;
  const beforeFitr = sighting?.fitr ? today < Date.parse(sighting.fitr) : Number(hijri.month) < 10;
  if (fastingStarted && beforeFitr) active.push("ramadan");
  if (month === 12 && day <= 30) active.push("christmas");
  return active;
}

export function untilNextBoundary(instant) {
  const timeOfDay = (instant.getTime() + MANILA_OFFSET) % DAY;
  return (timeOfDay < EVENING ? EVENING : DAY) - timeOfDay;
}
