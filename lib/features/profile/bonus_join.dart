/// Why the bonus card is empty and what joining gives.
String joinBonusHint(bool kk, int? joinBonuses) {
  final gift = joinBonuses != null && joinBonuses > 0;
  if (kk) {
    return 'Бонус жинау үшін qulpynai.kz сайтында бонустық бағдарламаға қосылыңыз${gift ? ' — қосылғаны үшін $joinBonuses бонус' : ''}';
  }
  return 'Чтобы копить бонусы, вступите в бонусную программу на сайте qulpynai.kz${gift ? ' — за вступление $joinBonuses бонусов' : ''}';
}
