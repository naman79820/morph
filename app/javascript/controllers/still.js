// True when motion is not wanted: the reduced-motion and simplified
// profiles, or the system's reduced-motion setting. The home page then shows
// the final state of every animation, with nothing playing by itself.
export const still = () =>
  ["reduced_motion", "simplified"].includes(document.documentElement.dataset.profile) ||
  matchMedia("(prefers-reduced-motion: reduce)").matches
