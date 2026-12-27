/** Dinheiro é sempre guardado em cêntimos (inteiros). */
export function formatKz(cents: number): string {
  if (!Number.isSafeInteger(cents)) throw new RangeError("valor inválido");
  const sign = cents < 0 ? "-" : "";
  const abs = Math.abs(cents);
  const units = String(Math.trunc(abs / 100)).replace(/\B(?=(\d{3})+(?!\d))/g, " ");
  const decimals = String(abs % 100).padStart(2, "0");
  return `${sign}${units},${decimals} Kz`;
}
