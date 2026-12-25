/**
 * Counts one request for `client` on `day` in `counts` ({day, total, clients}).
 * Returns the new counts, or null when a limit is reached.
 */
export function take(counts, day, client, limits) {
  const c = counts?.day === day ? counts : { day, total: 0, clients: {} };
  const used = c.clients[client] ?? 0;
  if (c.total >= limits.total || used >= limits.perClient) return null;
  return {
    day,
    total: c.total + 1,
    clients: { ...c.clients, [client]: used + 1 },
  };
}
