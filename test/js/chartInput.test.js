import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { isChartPan, pointIndexForKey } from '../../modules/chartInput.js';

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

describe('pointIndexForKey', () => {
  it('steps one week with the arrows and stops at the ends', () => {
    assert.equal(pointIndexForKey({ key: 'ArrowRight' }, 5, 9), 6);
    assert.equal(pointIndexForKey({ key: 'ArrowLeft' }, 5, 9), 4);
    assert.equal(pointIndexForKey({ key: 'ArrowRight' }, 9, 9), 9);
    assert.equal(pointIndexForKey({ key: 'ArrowLeft' }, 0, 9), 0);
  });

  it('jumps to the first and latest point with Home and End', () => {
    assert.equal(pointIndexForKey({ key: 'Home' }, 5, 9), 0);
    assert.equal(pointIndexForKey({ key: 'End' }, 5, 9), 9);
  });

  it('leaves browser shortcuts alone (Cmd / Alt + Left is Back)', () => {
    ['altKey', 'ctrlKey', 'metaKey'].forEach(modifier => {
      ['ArrowLeft', 'ArrowRight', 'Home', 'End'].forEach(key => {
        assert.equal(pointIndexForKey({ key, [modifier]: true }, 5, 9), null, `${modifier} + ${key}`);
      });
    });
  });

  it('ignores every other key', () => {
    ['ArrowUp', 'ArrowDown', 'a', 'Tab'].forEach(key => {
      assert.equal(pointIndexForKey({ key }, 5, 9), null, key);
    });
  });
});
