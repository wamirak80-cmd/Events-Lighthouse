import 'package:events_lighthouse/services/classify.dart';
import 'package:flutter_test/flutter_test.dart';

/// Headlines outside the app's field are hidden by rule; political or security ones stay.
void main() {
  test('lifestyle headlines are outside the field', () {
    expect(Classifier.isOffTopicTitle('لماذا تختلف رائحة العطر نفسه من شخص لآخر؟'), isTrue);
    expect(Classifier.isOffTopicTitle('أفضل العطور الشتوية لهذا الموسم'), isTrue);
    expect(Classifier.isOffTopicTitle('Why the same perfume smells different on each person'), isTrue);
    expect(Classifier.isOffTopicTitle('نصائح صحية لنوم أفضل في الشتاء'), isTrue);
  });

  test('political and security headlines stay', () {
    expect(Classifier.isOffTopicTitle('هجوم بطائرة مسيرة على مصنع عطور في الخرطوم'), isFalse);
    expect(Classifier.isOffTopicTitle('إيران تحذر من حرب في المنطقة'), isFalse);
    expect(Classifier.isOffTopicTitle('Sanctions are a recipe for escalation, Tehran says'), isFalse);
    expect(Classifier.isOffTopicTitle('وزير الخارجية التركي يزور بغداد'), isFalse);
  });
}
