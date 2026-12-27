import '../models/models.dart';

/// Descrição para comparar compras do mesmo lugar: sem diferença de maiúsculas nem espaços nas pontas.
String descriptionKey(String description) => description.trim().toLowerCase();

/// Categoria já usada em outro gasto com a mesma descrição (a mais recente), se houver.
/// [exceptId] é o próprio gasto, quando ele já está no app.
Category? suggestCategory(AppData data, String description, {String? exceptId}) {
  final cats = {for (final c in data.categories) c.id: c};
  final key = descriptionKey(description);
  for (final e in data.expenses.reversed) {
    if (e.id != exceptId && descriptionKey(e.description) == key && cats.containsKey(e.categoryId)) {
      return cats[e.categoryId];
    }
  }
  return null;
}

/// Categorias em que um gasto comum pode entrar. "Compras planejadas" fica de fora: ela vem dos planos.
List<Category> pickableCategories(AppData data) =>
    data.categories.where((c) => c.id != PurchasePlan.categoryId).toList();
