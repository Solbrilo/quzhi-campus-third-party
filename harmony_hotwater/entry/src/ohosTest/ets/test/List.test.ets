import abilityTest from './Ability.test';
import billPresentationTest from './BillPresentation.test';
import loginEncodingTest from './LoginEncoding.test';

export default function testsuite() {
  abilityTest();
  billPresentationTest();
  loginEncodingTest();
}
