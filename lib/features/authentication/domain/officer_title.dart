/// Which Safety Officer of the company this is. Both do the same work with
/// the same permissions ([AppRole.safetyOfficer]); the title is only shown,
/// and kept on records. Set by the Admin.
enum OfficerTitle {
  ssho,
  siteEngineer;

  static OfficerTitle? tryFromId(Object? id) {
    for (final title in values) {
      if (title.name == id) return title;
    }
    return null;
  }
}
