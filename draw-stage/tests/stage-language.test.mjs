// The page's own words, in English and in Simplified Chinese (beginStream {lang}). The quiz panel and the buttons over a
// finished drawing are the harness's; the model's question and its choices are the answer's, and stay as written.
import assert from 'node:assert/strict';
import test from 'node:test';
import { openStage } from './page-harness.mjs';

const words = page => page.window.drawStage.words;

// One question, answered right, then the score: the panel's words as a person reads them.
function quizPanel(page, begin = {}) {
  page.handle(Object.assign({ type: 'beginStream', w: 1280, h: 720 }, begin));
  page.handle({ type: 'feed', code: 'quiz([{ q: "What is 2 + 2?", choices: ["3", "4"], answer: 1 }])', done: true });
  page.runUntil('finished');
  const panel = page.made.find(node => node.attributes.class === 'quiz' || node.className === 'quiz');
  assert.ok(panel, 'the quiz panel was never made');
  const buttons = panel.querySelectorAll('.choices button');
  return { panel, buttons };
}

const textOf = node => node.descendants().map(child => child.textContent).filter(Boolean);

test('the page’s words are English unless the app asks for another language', () => {
  const page = openStage();
  const w = words(page);
  assert.equal(w.language(), 'en');
  assert.equal(w.questionCount(2, 3), 'Question 2 of 3');
  assert.equal(w.questionCount(1, 1), 'Question');
  assert.equal(w.rightFeedback({}), "Yes, that's right!");
  assert.equal(w.wrongFeedback({}, '4'), "Not quite: it's 4.");
  assert.equal(w.scoreLine(3, 3), 'You got 3 out of 3. Brilliant!');
  assert.equal(w.scoreLine(2, 3), 'You got 2 out of 3. Well done!');
  assert.equal(w.scoreLine(0, 3), 'You got 0 out of 3. Good try!');
  assert.equal(w.spokenChoices(['3', '4']), '3 or 4?');
  assert.equal(w.spokenChoices(['1', '2', '3']), '1, 2 or 3?');
  assert.equal(w.spokenChoices(['only']), 'only');
  assert.equal(w.noPhotoFound(), 'no photo found');
});

test('a lang of zh-CN turns the quiz panel’s words Chinese and leaves the model’s words alone', () => {
  const page = openStage();
  const { panel } = quizPanel(page, { lang: 'zh-CN' });
  const w = words(page);
  assert.equal(w.language(), 'zh-CN');
  assert.equal(w.questionCount(1, 1), '题目');
  assert.equal(w.questionCount(2, 3), '第 2 题（共 3 题）');
  assert.equal(w.rightFeedback({}), '答对了！');
  assert.equal(w.wrongFeedback({}, '4'), '不太对，是4。');
  assert.equal(w.scoreLine(3, 3), '你答对了 3 题，共 3 题。太棒了！');
  assert.equal(w.scoreLine(2, 3), '你答对了 2 题，共 3 题。做得不错！');
  assert.equal(w.scoreLine(0, 3), '你答对了 0 题，共 3 题。再试试！');
  assert.equal(w.spokenChoices(['3', '4']), '3，或 4？');
  assert.equal(w.spokenChoices(['1', '2', '3']), '1，2，或 3？');
  assert.equal(w.noPhotoFound(), '没有找到图片');
  // The question and its choices are the model's, in whatever language it wrote them.
  assert.ok(textOf(panel).includes('What is 2 + 2?'));

  // The words the page says carry the Chinese count and the model's question exactly as written.
  const said = page.sent.filter(message => message.type === 'say').map(message => message.text);
  assert.ok(said.some(text => text === 'What is 2 + 2? 3，或 4？'), said.join(' | '));
});

test('the quiz says “Question X of Y” in English by default', () => {
  const page = openStage();
  const { panel } = quizPanel(page);
  assert.ok(textOf(panel).includes('Question'));
  const said = page.sent.filter(message => message.type === 'say').map(message => message.text);
  assert.ok(said.some(text => text === 'What is 2 + 2? 3 or 4?'), said.join(' | '));
});

test('a model-written right and wrong line is said as written, in either language', () => {
  const page = openStage();
  page.handle({ type: 'beginStream', w: 1280, h: 720, lang: 'zh-CN' });
  const w = words(page);
  assert.equal(w.rightFeedback({ right: '没错，就是这样' }), '没错，就是这样');
  assert.equal(w.wrongFeedback({ wrong: '再想想' }, '4'), '再想想');
});

test('the buttons over a drawing and the grip speak the language the app asked for', () => {
  const page = openStage();
  const tools = page.nodes.tools;
  const labels = {};
  for (const [attributes, label] of [[{ 'data-act': 'quiz' }, 'Quiz me'], [{ 'data-save': 'picture' }, 'Picture'], [{ 'data-save': 'video' }, 'Video']]) {
    const button = new (tools.constructor)('button');
    Object.assign(button.attributes, attributes);
    const labelNode = new (tools.constructor)('span');
    labelNode.className = 'label';
    labelNode.textContent = label;
    button.appendChild(labelNode);
    labels[JSON.stringify(attributes)] = labelNode;
    tools.appendChild(button);
  }
  page.handle({ type: 'beginStream', w: 1280, h: 720, lang: 'zh-CN' });
  assert.equal(labels['{"data-act":"quiz"}'].textContent, '考考我');
  assert.equal(labels['{"data-save":"picture"}'].textContent, '图片');
  assert.equal(labels['{"data-save":"video"}'].textContent, '视频');
  assert.equal(page.nodes.grip.title, '拖动可以放大或缩小这幅画');

  // A later stream in English puts them back.
  page.handle({ type: 'beginStream', w: 1280, h: 720, lang: 'en' });
  assert.equal(labels['{"data-act":"quiz"}'].textContent, 'Quiz me');
  assert.equal(page.nodes.grip.title, 'Drag to make the drawing bigger or smaller');
});

test('the page’s chrome is untouched without a lang, so the Windows twin keeps reading English', () => {
  const page = openStage();
  page.handle({ type: 'beginStream', w: 1280, h: 720 });
  assert.equal(words(page).language(), 'en');
  assert.equal(words(page).questionCount(2, 3), 'Question 2 of 3');
});
