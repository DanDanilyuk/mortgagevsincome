import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import { filterStates, bestMatch, stepOptionIndex } from '../../modules/stateSearch.js';

const items = [
  { code: 'ALL', name: 'U.S.A', aliases: ['us', 'united states'] },
  { code: 'CA', name: 'California' },
  { code: 'ME', name: 'Maine' },
  { code: 'NE', name: 'Nebraska' },
  { code: 'NV', name: 'Nevada' },
  { code: 'NY', name: 'New York' },
  { code: 'NC', name: 'North Carolina' },
  { code: 'VA', name: 'Virginia' },
  { code: 'WV', name: 'West Virginia' },
];
const codes = list => list.map(it => it.code);

describe('filterStates', () => {
  it('returns everything for an empty query', () => {
    assert.equal(filterStates(items, '  ').length, items.length);
  });

  it('puts an exact code match first', () => {
    assert.equal(codes(filterStates(items, 'ne'))[0], 'NE');
  });

  it('ranks name prefixes above substrings', () => {
    assert.deepEqual(codes(filterStates(items, 'new')), ['NY']);
    // NE exact code, then Nevada / New York prefixes, then Maine (substring) last.
    assert.deepEqual(codes(filterStates(items, 'ne')), ['NE', 'NV', 'NY', 'ME']);
  });

  it('matches word prefixes inside multi-word names', () => {
    assert.deepEqual(codes(filterStates(items, 'york')), ['NY']);
  });

  it('prefers the exact name over a longer name containing it', () => {
    assert.deepEqual(codes(filterStates(items, 'virginia')), ['VA', 'WV']);
  });

  it('finds the national view by US / USA / alias, ignoring dots', () => {
    assert.equal(codes(filterStates(items, 'us'))[0], 'ALL');
    assert.equal(codes(filterStates(items, 'USA'))[0], 'ALL');
    assert.equal(codes(filterStates(items, 'u.s.a'))[0], 'ALL');
    assert.equal(codes(filterStates(items, 'united'))[0], 'ALL');
  });

  it('is case-insensitive and trims whitespace', () => {
    assert.deepEqual(codes(filterStates(items, '  MAINE ')), ['ME']);
  });

  it('returns an empty list when nothing matches', () => {
    assert.deepEqual(filterStates(items, 'zzz'), []);
  });
});

describe('bestMatch', () => {
  it('is the top-ranked state for a typed query', () => {
    assert.equal(bestMatch(items, 'ne').code, 'NE');
    assert.equal(bestMatch(items, ' virginia ').code, 'VA');
  });

  it('is null when nothing was typed, not the first state in the list', () => {
    assert.equal(bestMatch(items, ''), null);
    assert.equal(bestMatch(items, '   '), null);
  });

  it('is null for a query that is only dots, which the search ignores', () => {
    assert.equal(bestMatch(items, '.'), null);
  });

  it('is null when nothing matches', () => {
    assert.equal(bestMatch(items, 'zzz'), null);
  });
});

describe('stepOptionIndex', () => {
  it('moves down and up one option from the highlighted one', () => {
    assert.equal(stepOptionIndex(1, 2, -1, 5), 3);
    assert.equal(stepOptionIndex(-1, 2, -1, 5), 1);
  });

  it('stops at the ends of the list', () => {
    assert.equal(stepOptionIndex(1, 4, -1, 5), 4);
    assert.equal(stepOptionIndex(-1, 0, -1, 5), 0);
  });

  it('starts at the first option going down and the last going up when nothing is highlighted', () => {
    assert.equal(stepOptionIndex(1, -1, -1, 5), 0);
    assert.equal(stepOptionIndex(-1, -1, -1, 5), 4);
  });

  it('starts beside the committed option when nothing is highlighted yet', () => {
    assert.equal(stepOptionIndex(1, -1, 2, 5), 3);
    assert.equal(stepOptionIndex(-1, -1, 2, 5), 1);
  });

  it('ignores the committed option once something is highlighted', () => {
    assert.equal(stepOptionIndex(1, 0, 3, 5), 1);
  });

  it('returns -1 for an empty list', () => {
    assert.equal(stepOptionIndex(1, -1, -1, 0), -1);
    assert.equal(stepOptionIndex(-1, -1, -1, 0), -1);
  });
});
