/** A size as people write it. Rounded down, so that nothing larger is promised. */
export function sizeText(bytes: number) {
  const [unit, name] = bytes >= 1e6 ? [1e6, "MB"] : bytes >= 1000 ? [1000, "KB"] : [1, "bytes"];
  return `${Math.floor((bytes / unit) * 10) / 10} ${name}`;
}
