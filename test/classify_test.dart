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

  test('strict check for unscreened news (PCs off)', () {
    // In: clearly political or security.
    expect(Classifier.isClearlyInField('Ukraine peace talks ‘stuck’ due to Russia, Rutte says'), isTrue);
    expect(Classifier.isClearlyInField('طهران تربط استئناف المفاوضات النووية بموافقة المرشد'), isTrue);
    expect(Classifier.isClearlyInField('«حزب الله» يصعد ضد الحكومة... ويتمسك بمقاعده فيها'), isTrue);
    expect(Classifier.isClearlyInField('Romania rejects Russia’s demands for NATO troops to leave Eastern Europe'), isTrue);
    // Out: everything else, even when the rules alone would let it through.
    expect(Classifier.isClearlyInField('نور بارودي تنال لقب ملكة جمال لبنان لعام 2026'), isFalse);
    expect(Classifier.isClearlyInField('Tesla and SpaceX end talks over blockbuster merger'), isFalse);
    expect(Classifier.isClearlyInField('Belgian murderer swaps clothes with daughter to escape prison'), isFalse);
    expect(Classifier.isClearlyInField('رحيل هاني مهنا، الموسيقار الذي جدّد صوت الطرب الشرقي'), isFalse);
    expect(Classifier.isClearlyInField('لماذا تختلف رائحة العطر نفسه من شخص لآخر؟'), isFalse);
  });
}
