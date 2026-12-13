// Molecules (issue #119): the worker's own marks for a molecule, with no page. A structure asked for flat is drawn
// in pen the way a chemistry book writes it, inside its box; and atoms in an aromatic ring get the right hydrogens.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import vm from 'node:vm';

const source = readFileSync(join(dirname(fileURLToPath(import.meta.url)), '..', 'stage-worker.js'), 'utf8');

// Runs a program in the real worker and hands back what it would send the page.
function run(code) {
  let sent = null;
  const self = { console: { log() {}, warn() {}, error() {} }, postMessage: data => { sent = JSON.parse(JSON.stringify(data)); } };
  self.self = self;
  vm.createContext(self);
  vm.runInContext(source, self, { filename: 'stage-worker.js' });
  self.onmessage({ data: { type: 'begin', w: 1280, h: 720 } });
  self.onmessage({ data: { type: 'run', seq: 1, code } });
  return sent;
}
const words = ran => ran.marks.filter(m => m.do === 'text').map(m => m.text);
const lines = ran => ran.marks.filter(m => m.do === 'line');
const spheres = ran => ran.marks.filter(m => m.do === 'part3d' && m.kind === 'sphere');
const BOX = { x: 200, y: 100, w: 600, h: 400 };
const flat = smiles => run(`molecule(${BOX.x}, ${BOX.y}, ${BOX.w}, ${BOX.h}, {smiles: '${smiles}', style: 'flat'})`);

test('a flat structure is pen strokes and letters, with no 3D figure', () => {
  const ran = flat('CC(=O)c1ccccc1'); // acetophenone, one of the issue's three
  assert.equal(ran.error, null);
  assert.deepEqual(ran.warnings, []);
  assert.equal(ran.marks.filter(m => m.do === 'figure' || m.do === 'part3d').length, 0);
  // The end carbon and the oxygen are written; the ring's corners and the carbonyl carbon are not.
  assert.deepEqual(words(ran).sort(), ['CH₃', 'O'].sort());
  // Six ring bonds, ring to carbon, carbon to methyl, and two lines for the double bond; a circle in the ring.
  assert.equal(lines(ran).length, 10);
  assert.equal(ran.marks.filter(m => m.do === 'ellipse').length, 1);
});

test('a triple bond is three lines, a double bond two, and hydrogens are written beside their atom', () => {
  const alkyne = flat('C#CC(F)CC'); // 3-fluoropent-1-yne
  assert.equal(lines(alkyne).length, 3 + 1 + 1 + 1 + 1);
  assert.deepEqual(words(alkyne).map(w => w.replace(/^H(.*)C$/, 'C H$1').replace('C H', 'CH')).sort(), ['CH', 'CH₃', 'F']);
  assert.deepEqual(words(flat('C')), ['CH₄']);
  assert.deepEqual(words(flat('O')), ['H₂O']);
  assert.deepEqual(words(flat('N')), ['NH₃']);
  assert.deepEqual(words(flat('Cl')), ['HCl']);
  assert.deepEqual(words(flat('O=C=O')), ['O', 'O']);
  assert.equal(lines(flat('O=C=O')).length, 4);
  // One hydrogen is a bare H, never "H1".
  assert.ok(words(flat('CCO')).some(w => w === 'OH' || w === 'HO'));
  assert.ok(words(flat('CC(=O)O')).every(w => !/\d/.test(w)));
});

test('every stroke and letter of a flat structure is inside the box it was given', () => {
  for (const smiles of ['CC(=O)c1ccccc1', 'C#CC(F)CC', 'CC(=O)Oc1ccccc1C(=O)O', 'Cn1cnc2c1c(=O)n(C)c(=O)n2C', 'OCC1OC(O)C(O)C(O)C1O', 'CC(C)Cc1ccc(cc1)C(C)C(=O)O', 'C1CCCCC1', 'CC(C)(C)O']) {
    const ran = flat(smiles);
    assert.equal(ran.error, null, smiles);
    const spots = lines(ran).flatMap(m => m.pts).concat(ran.marks.filter(m => m.do === 'text').map(m => m.at));
    assert.ok(spots.length > 0, smiles);
    for (const [px, py] of spots) {
      assert.ok(px >= BOX.x && px <= BOX.x + BOX.w && py >= BOX.y && py <= BOX.y + BOX.h, `${smiles}: ${px}, ${py}`);
    }
    // No two atoms' letters on top of each other.
    const letters = ran.marks.filter(m => m.do === 'text');
    for (let i = 0; i < letters.length; i++) for (let j = i + 1; j < letters.length; j++) {
      assert.ok(Math.hypot(letters[i].at[0] - letters[j].at[0], letters[i].at[1] - letters[j].at[1]) > letters[i].size * 0.9, `${smiles}: ${letters[i].text} on ${letters[j].text}`);
    }
  }
});

test('a flat structure names its atoms where the program asks', () => {
  const ran = run(`const m = molecule(200, 100, 600, 400, {smiles: 'CC(=O)c1ccccc1', style: 'flat'}); m.label('O', 'carbonyl'); m.label('ring', 'benzene ring'); m.label('Zz', 'nothing'); m.view({turn: 30});`);
  assert.equal(ran.error, null);
  assert.ok(words(ran).includes('carbonyl') && words(ran).includes('benzene ring'));
  assert.ok(!words(ran).includes('nothing'));
  assert.equal(ran.warnings.length, 1);
});

test('without style flat a molecule is still the 3D model', () => {
  const ran = run(`molecule(200, 100, 600, 400, {smiles: 'CCO'})`);
  assert.equal(ran.marks.filter(m => m.do === 'figure').length, 1);
  assert.equal(lines(ran).length, 0);
});

test('atoms in an aromatic ring get their real hydrogens', () => {
  const atoms = smiles => run(`const m = molecule(200, 100, 600, 400, {smiles: '${smiles}'}); text(10, 10, String(m.atoms))`).marks.find(m => m.do === 'text').text;
  assert.equal(atoms('Cn1cnc2c1c(=O)n(C)c(=O)n2C'), '24'); // caffeine, C8H10N4O2: it had 27
  assert.equal(atoms('c1ccsc1'), '9');   // thiophene, C4H4S: it had 10
  assert.equal(atoms('c1ccncc1'), '11'); // pyridine, C5H5N
  assert.equal(atoms('c1cc[nH]c1'), '10'); // pyrrole, C4H5N
  assert.equal(atoms('c1ccccc1'), '12'); // benzene
  assert.equal(atoms('CN1C=NC2=C1C(=O)N(C(=O)N2C)C'), '24'); // caffeine written with its double bonds
});
