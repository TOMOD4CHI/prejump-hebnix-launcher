// Runs in the page's own world, the only place React's markers are visible.
// Changing the page before React has taken it over makes React discard the
// server-rendered HTML and rebuild everything, so content.js waits for this.
(() => {
  const GIVE_UP = Date.now() + 15000;
  const owned = () => {
    const last = [...document.querySelectorAll("#app *")].pop();
    return last && Object.keys(last).some((key) => key.startsWith("__reactFiber"));
  };
  const timer = setInterval(() => {
    if (!owned() && Date.now() < GIVE_UP) return;
    clearInterval(timer);
    // let the pass that is running finish
    setTimeout(() => {
      document.documentElement.dataset.hebnixReady = "1";
      document.dispatchEvent(new Event("hebnix-ready"));
    }, 50);
  }, 100);
})();
