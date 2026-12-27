/**
 * Counts `amount` for `client` on `day` in `counts` ({day, total, clients}).
 * Returns the new counts, or null when that would pass a limit.
 */
export function take(counts, day, client, limits, amount = 1) {
  const c = counts?.day === day ? counts : { day, total: 0, clients: {} };
  const used = c.clients[client] ?? 0;
  // Written so that a missing limit refuses instead of allowing everything.
  const fits = c.total + amount <= limits.total && used + amount <= limits.perClient;
  if (!fits) return null;
  return {
    day,
    total: c.total + amount,
    clients: { ...c.clients, [client]: used + amount },
  };
}
