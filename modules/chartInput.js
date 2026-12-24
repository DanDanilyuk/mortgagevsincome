// Decisions about raw input on the chart. Pure: app.js passes in the event.

// Whether a drag that just started should pan the chart. The canvas is touch-action: pan-y, so
// the browser turns a mostly vertical touch drag into a page scroll; the chart must not also
// start a pan. A mouse drag never scrolls the page, so its direction doesn't matter.
export const isChartPan = ({ pointerType, deltaX, deltaY }) =>
  pointerType === 'mouse' || Math.abs(deltaX) > Math.abs(deltaY);
