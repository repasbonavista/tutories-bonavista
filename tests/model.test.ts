import {test} from 'node:test';
import assert from 'node:assert/strict';
import {normalize, thursdays, range, calendarDays, holidayLabel, validFamilyDay, randomThreeDigitCode, monthLabel} from '../src/model.ts';
test('codi sense distinció de majúscules',()=>{
  for(const student of ['mar','MAR','mAr',' Mar '])assert.deepEqual(normalize({student}),{student:'MAR'});
  assert.equal(normalize({student:'àl'}).student,'ÀL');
  for(const student of ['', 'ABCD','123'])assert.throws(()=>normalize({student}));
});
test('només dijous i dos torns',()=>{
  assert.deepEqual(thursdays('2027-01'),['2027-01-07','2027-01-14','2027-01-21','2027-01-28']);
  assert.equal(range('14:30'),'14:30 – 15:00');
});
test('calendari familiar des del 14 de gener i dies no lectius',()=>{
  assert.equal(validFamilyDay('2027-01-13'),false);
  assert.equal(validFamilyDay('2027-01-14'),true);
  assert.equal(validFamilyDay('2027-03-11'),false);
  assert.equal(validFamilyDay('2027-03-18'),false);
  assert.equal(validFamilyDay('2027-03-25'),false);
  assert.equal(holidayLabel('2027-03-18'),'Dies no lectius');
  assert.equal(holidayLabel('2027-03-25'),'Vacances de Pasqua');
  assert.equal(calendarDays('2027-01')[4],'2027-01-01');
  assert.equal(monthLabel('2027-01'),'gener del 2027');
});
test('codi de cita de tres xifres, inclosos els zeros inicials',()=>{
  for(let i=0;i<100;i++)assert.match(randomThreeDigitCode(),/^\d{3}$/);
});
