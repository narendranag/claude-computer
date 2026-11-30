/** "© 2024–2026 Name", or "© 2026 Name" in the first year. For the footer. The clock is a parameter, so a test hands in the time it needs. */
export function copyrightLine(
  owner: string,
  since: number,
  now: () => Date = () => new Date(),
): string {
  const year = now().getFullYear();
  const years = since >= year ? `${year}` : `${since}–${year}`;
  return owner ? `© ${years} ${owner}` : `© ${years}`;
}
