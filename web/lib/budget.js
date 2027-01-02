// How much each visitor may ask for, on a server others can reach. A point is
// one keyword searched or one article opened; points come back over time.
import net from "node:net";

/** One per network: a home or phone has a whole /64 of IPv6 addresses. */
export function visitorOf(address = "") {
  const mapped = /^::ffff:(\d+\.\d+\.\d+\.\d+)$/i.exec(address)?.[1];
  if (mapped || net.isIP(address) !== 6) return mapped ?? address;
  const [head, tail] = address.toLowerCase().split("%")[0].split("::");
  const front = head ? head.split(":") : [], back = tail ? tail.split(":") : [];
  const groups = tail === undefined ? front : [...front, ...Array(Math.max(8 - front.length - back.length, 0)).fill("0"), ...back];
  return groups.slice(0, 4).map((group) => parseInt(group, 16).toString(16)).join(":");
}

export class Budget {
  #points = new Map(); #capacity; #perMinute;
  /** Enough at once for two refreshes of the 200 keywords the app allows. */
  constructor({ capacity = 400, perMinute = 30 } = {}) { this.#capacity = capacity; this.#perMinute = perMinute; }
  get size() { return this.#points.size; }
  /** Takes `cost` points, or returns the seconds until there are enough. */
  spend(visitor, cost, now = Date.now()) {
    const left = (entry) => Math.min(this.#capacity, entry.left + ((now - entry.at) / 60_000) * this.#perMinute);
    // Someone back at the full amount is the same as someone new.
    if (this.#points.size >= 5000) for (const [key, entry] of this.#points) if (left(entry) >= this.#capacity) this.#points.delete(key);
    const entry = this.#points.get(visitor), points = entry ? left(entry) : this.#capacity;
    if (points < cost) return Math.ceil(((cost - points) / this.#perMinute) * 60);
    this.#points.set(visitor, { left: points - cost, at: now });
    return 0;
  }
}
