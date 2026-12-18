Set<String> effectivePermissions(
  Set<String> inherited,
  Set<String> grants,
  Set<String> denials,
) => {...inherited, ...grants}.difference(denials);
