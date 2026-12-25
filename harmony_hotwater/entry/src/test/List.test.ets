import widgetStateTest from './WidgetState.test';
import themeTest from './Theme.test';
import updateBalanceTest from './UpdateBalance.test';
import activityTest from './AnonymousActivity.test';
import campusDataTest from './CampusData.test';
import localUnitTest from './LocalUnit.test';
import feedbackClientTest from './FeedbackClient.test';
import feedbackHistoryStoreTest from './FeedbackHistoryStore.test';
import qzxyLoginClientTest from './QzxyLoginClient.test';

export default function testsuite() {
  localUnitTest();
  campusDataTest();
  themeTest();
  widgetStateTest();
  updateBalanceTest();
  activityTest();
  feedbackClientTest();
  feedbackHistoryStoreTest();
  qzxyLoginClientTest();
}
