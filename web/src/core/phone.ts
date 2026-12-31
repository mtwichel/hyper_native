import type { HyperElement } from "./element.ts";

// The same in every client. web/test/phone-cases.json has what each must answer.

/**
 * A country, its code, what comes before a number within the country, what comes before one abroad, and how numbers
 * look. A look may be for some first digits only, and starts with 0 if numbers are written with one.
 */
const table = `
US|1|1|011|(###) ###-####
CA|1|1|011|(###) ###-####
MX|52||00|33,55,56,81:## #### ####|### ### ####
BR|55|0||##9:(##) #####-####|(##) ####-####
GB|44|0|00|20,23,24,28,29:0## #### ####|11,1#1,3,8,9:0### ### ####|0#### ######
IE|353|0|00|1:0# ### ####|0## ### ####
FR|33|0|00|0# ## ## ## ##
DE|49|0|00|15,16,17:0### ########|0### ### ### ###
AT|43|0|00|0### ### ### ###
CH|41|0|00|0## ### ## ##
ES|34||00|### ## ## ##
PT|351||00|### ### ###
IT|39||00|3:### ### ####|## #### ####
NL|31|0|00|6:0# ########|0## ### ####
BE|32|0|00|4:0### ## ## ##|2,3,9:0# ### ## ##|0## ## ## ##
SE|46|0|00|8:0# ### ### ##|0## ### ## ##
NO|47||00|4,9:### ## ###|## ## ## ##
DK|45||00|## ## ## ##
FI|358|0|00|0## ### ####
PL|48||00|### ### ###
CZ|420||00|### ### ###
TR|90|0|00|0### ### ## ##
IL|972|0|00|5:0##-###-####|0#-###-####
AE|971|0|00|5:0## ### ####|0# ### ####
ZA|27|0|00|0## ### ####
IN|91|0|00|##### #####
SG|65||001|#### ####
HK|852||001|#### ####
CN|86|0|00|10:0## #### ####|1:### #### ####|0### #### ####
JP|81|0|010|120:0###-###-###|50,70,80,90:0##-####-####|3,6:0#-####-####|0##-###-####
KR|82|0|001|2:0#-####-####|0##-####-####
AU|61|0|0011|4:0### ### ###|13,18:#### ### ###|0# #### ####
NZ|64|0|00|2:0## ### ####|0# ### ####`;

const countries = table.trim().split("\n").map((line) => {
  const [name, code, trunk, exit, ...looks] = line.split("|");
  return { name, code, trunk, exit, looks };
});
type Country = (typeof countries)[number];

const named = (name?: string) => countries.find((each) => each.name === name?.toUpperCase());
const calledBy = (digits: string) => countries.find((each) => digits.startsWith(each.code));

/** The digit or leading plus that a character stands for, in any of the scripts that phone keypads have. */
function significant(character: string, isFirst: boolean): string {
  if (isFirst && (character === "+" || character === "\uff0b")) return "+";
  const code = character.charCodeAt(0);
  const zero = [0x30, 0x660, 0x6f0, 0xff10].find((zero) => code >= zero && code < zero + 10);
  return zero === undefined ? "" : String(code - zero);
}

/** Only the digits, and a plus in front of them. */
export function digitsOf(text: string): string {
  let digits = "";
  for (let i = 0; i < text.length; i++) digits += significant(text[i], !digits);
  return digits;
}

const threes = (digits: string) => (digits.match(/.{1,3}/g) ?? []).join(" ");

/** Fills in a look. What doesn't fit follows at the end. */
function fill(look: string, digits: string): string {
  let text = "";
  let between = "";
  let used = 0;
  for (const character of look) {
    if (used === digits.length) return text;
    if (character === "#") {
      text += between + digits[used++];
      between = "";
    } else between += character;
  }
  return text + digits.slice(used);
}

function lookOf(country: Country, digits: string): string {
  for (const each of country.looks) {
    const [starts, look] = each.split(":");
    if (look === undefined) return each;
    const fits = (start: string) =>
      digits.length >= start.length && [...start].every((character, i) => character === "#" || character === digits[i]);
    if (starts.split(",").some(fits)) return look;
  }
  return "";
}

function within(country: Country, digits: string): string {
  const trunk = country.trunk && digits.startsWith(country.trunk) ? country.trunk : "";
  const rest = digits.slice(trunk.length);
  const look = lookOf(country, rest);
  const isJoined = look.startsWith("0");
  return trunk + (trunk && rest && !isJoined ? " " : "") + fill(isJoined ? look.slice(1) : look, rest);
}

function abroad(digits: string): string {
  const country = calledBy(digits);
  const length = country?.code.length ?? (/^7/.test(digits) ? 1 : /^(2[07]|3[0-469]|4[013-9]|5[1-8]|6[0-6]|8[1246]|9[0-58])/.test(digits) ? 2 : 3);
  const rest = digits.slice(length);
  return digits.slice(0, length) + (rest && " ") + (country ? within(country, rest) : threes(rest));
}

function look(digits: string, country?: Country): string {
  if (digits.startsWith("+")) return "+" + abroad(digits.slice(1));
  if (!country) return threes(digits);
  if (country.exit && digits.startsWith(country.exit)) {
    const rest = digits.slice(country.exit.length);
    return country.exit + (rest && " ") + abroad(rest);
  }
  return within(country, digits);
}

/**
 * Formats a number while it is typed, and says where the cursor goes: after the same digit, or with `skips` before the
 * next one. It never adds, drops or moves a digit.
 */
export function formatPhone(text: string, cursor: number, country?: string, skips = false) {
  const formatted = look(digitsOf(text), named(country));
  const before = digitsOf(text.slice(0, cursor)).length;
  let at = 0;
  for (let count = 0; at < formatted.length; at++) {
    const isDigit = /[0-9+]/.test(formatted[at]);
    if (count === before && (isDigit || !skips)) break;
    if (isDigit) count++;
  }
  return { text: formatted, cursor: at };
}

/** What the server gets: `+`, the country's code and the number, or only the digits if the country isn't known. */
export function sentPhone(text: string, country?: string): string {
  const digits = digitsOf(text);
  const home = named(country);
  const whole = ({ code, trunk }: Country, number: string) => {
    while (trunk && number.startsWith(trunk)) number = number.slice(trunk.length);
    return code + number;
  };
  let rest: string;
  if (digits.startsWith("+")) rest = digits.slice(1);
  else if (!home) return digits;
  else if (home.exit && digits.startsWith(home.exit)) rest = digits.slice(home.exit.length);
  else {
    rest = whole(home, digits);
    return rest === home.code ? "" : "+" + rest;
  }
  const other = calledBy(rest);
  if (other) rest = whole(other, rest.slice(other.code.length));
  return rest && "+" + rest;
}

/** How a number from the server looks: as people in the country write it, or with its code if it is from another one. */
export function shownPhone(value: string, country?: string): string {
  const home = named(country);
  if (home && value.startsWith("+" + home.code)) {
    const number = value.slice(1 + home.code.length);
    const text = within(home, (lookOf(home, number).startsWith("0") ? "0" : "") + number);
    if (sentPhone(text, country) === value) return text;
  }
  return formatPhone(value, 0, country).text;
}

/** An input's value as the server gets it. */
export const normalized = (element: HyperElement, value: string) =>
  element.tag === "text-field" && element.get("kind") === "phone" ? sentPhone(value, element.get("country")) : value;
