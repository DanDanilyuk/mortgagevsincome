// Decisions about raw input on the chart. Pure: app.js passes in the event.

// Whether a drag that just started should pan the chart. The canvas is touch-action: pan-y, so
// the browser turns a mostly vertical touch drag into a page scroll; the chart must not also
// start a pan. A mouse drag never scrolls the page, so its direction doesn't matter.
export const isChartPan = ({ pointerType, deltaX, deltaY }) =>
  pointerType === 'mouse' || Math.abs(deltaX) > Math.abs(deltaY);

// The point a key press moves the selection to, or null when the key isn't the chart's. Keys
// held with Alt, Ctrl or Cmd belong to the browser: Cmd + Left and Alt + Left go back a page.
export const pointIndexForKey = ({ key, altKey, ctrlKey, metaKey }, index, last) => {
  if (altKey || ctrlKey || metaKey) return null;
  if (key === 'ArrowRight') return Math.min(last, index + 1);
  if (key === 'ArrowLeft') return Math.max(0, index - 1);
  if (key === 'Home') return 0;
  if (key === 'End') return last;
  return null;
};
