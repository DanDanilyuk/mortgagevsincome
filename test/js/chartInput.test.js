import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { isChartPan } from '../../modules/chartInput.js';

describe('isChartPan', () => {
  it('pans the chart on a sideways touch drag', () => {
    assert.equal(isChartPan({ pointerType: 'touch', deltaX: 14, deltaY: 5 }), true);
    assert.equal(isChartPan({ pointerType: 'touch', deltaX: -14, deltaY: -5 }), true);
  });

  it('leaves a mostly vertical touch drag to page scrolling', () => {
    assert.equal(isChartPan({ pointerType: 'touch', deltaX: 5, deltaY: 14 }), false);
    assert.equal(isChartPan({ pointerType: 'touch', deltaX: -5, deltaY: -14 }), false);
    assert.equal(isChartPan({ pointerType: 'pen', deltaX: 0, deltaY: 12 }), false);
  });

  it('leaves an exact diagonal to the page, as browsers do for touch-action: pan-y', () => {
    assert.equal(isChartPan({ pointerType: 'touch', deltaX: 10, deltaY: -10 }), false);
  });

  it('pans on any mouse drag, which never scrolls the page', () => {
    assert.equal(isChartPan({ pointerType: 'mouse', deltaX: 2, deltaY: 14 }), true);
  });
});
