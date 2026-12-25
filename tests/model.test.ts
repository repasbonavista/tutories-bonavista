import {test} from 'node:test';
import assert from 'node:assert/strict';
import {normalize, thursdays, range} from '../src/model.ts';
test('codi sense distinció de majúscules',()=>{
  for(const student of ['mar','MAR','mAr',' Mar '])assert.deepEqual(normalize({student,reason:' Tema '}),{student:'MAR',reason:'Tema'});
  assert.equal(normalize({student:'àl',reason:'Tema'}).student,'ÀL');
  for(const student of ['', 'ABCD','123'])assert.throws(()=>normalize({student,reason:'Tema'}));
});
test('motiu obligatori i curt',()=>{
  for(const reason of ['',' ', 'a'.repeat(161)])assert.throws(()=>normalize({student:'ABC',reason}));
});
test('només dijous i dos torns',()=>{
  assert.deepEqual(thursdays('2027-01'),['2027-01-07','2027-01-14','2027-01-21','2027-01-28']);
  assert.equal(range('14:30'),'14:30 – 15:00');
});
