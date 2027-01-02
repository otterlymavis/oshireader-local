/** Makes Back leave the article, not the app, where the reader covers the list. */
export function readerHistory({ history, isNarrow, isReading, leave }) {
  // back() finishes later; its popstate must not close what was opened since.
  let isGoingBack = false;
  const push = () => history.pushState({ article: true }, "");
  return {
    /** Before an article opens. */
    opening() { if (isNarrow() && !isReading() && !isGoingBack) push(); },
    /** After one closed in the app itself. */
    closed() {
      if (isGoingBack || !history.state?.article) return;
      isGoingBack = true;
      history.back();
    },
    popped() {
      if (!isGoingBack) { if (isReading()) leave(); return; }
      isGoingBack = false;
      if (isReading() && isNarrow()) push();
    },
  };
}
