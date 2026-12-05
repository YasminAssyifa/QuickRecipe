import 'package:cloud_firestore/cloud_firestore.dart';

const questionLimit = 500;
const answerLimit = 4000;

class ChatMessage {
  const ChatMessage({required this.fromUser, required this.text});
  final bool fromUser;
  final String text;
}

class ChatExchange {
  const ChatExchange({
    required this.id,
    required this.question,
    required this.answer,
    this.recipes = const [],
  });
  final String id, question, answer;

  /// Recipe cards shown under the answer.
  final List<SavedCard> recipes;
  List<ChatMessage> get messages => [
    ChatMessage(fromUser: true, text: question),
    ChatMessage(fromUser: false, text: answer),
  ];
  Map<String, dynamic> toMap() => {
    'question': question,
    'answer': answer,
    if (recipes.isNotEmpty)
      'recipes': [for (final card in recipes) card.toMap()],
  };
  factory ChatExchange.fromMap(String id, Map<String, dynamic> data) =>
      ChatExchange(
        id: id,
        question: data['question'] as String? ?? '',
        answer: data['answer'] as String? ?? '',
        recipes: [
          for (final card in (data['recipes'] as List?) ?? const [])
            if (card is Map) SavedCard.fromMap(Map<String, dynamic>.from(card)),
        ],
      );
}

/// A recipe card as stored with a chat answer: the recipe id plus the fridge
/// ingredients it showed at the time.
class SavedCard {
  const SavedCard(
    this.recipeId, {
    this.available = const [],
    this.missing = const [],
  });
  SavedCard.of(RecipeSuggestion card)
    : this(card.recipe.id, available: card.available, missing: card.missing);
  factory SavedCard.fromMap(Map<String, dynamic> data) => SavedCard(
    '${data['id'] ?? ''}',
    available: [
      for (final name in (data['available'] as List?) ?? const []) '$name',
    ],
    missing: [
      for (final name in (data['missing'] as List?) ?? const []) '$name',
    ],
  );
  final String recipeId;
  final List<String> available, missing;
  Map<String, dynamic> toMap() => {
    'id': recipeId,
    if (available.isNotEmpty) 'available': available,
    if (missing.isNotEmpty) 'missing': missing,
  };
}

/// Filter chosen in the "Meal preference" menu. It stays active for every
/// recipe suggestion until the user picks another option.
enum MealPreference {
  none,
  quick,
  fridge,
  fewIngredients,
  lowCalorie,
  vegetarian,
  notSpicy,
  budget,
  lunchbox,
  kidFriendly,
}

/// A recipe shown as a card under the latest answer. [available] and
/// [missing] are filled only for suggestions based on the user's fridge.
class RecipeSuggestion {
  const RecipeSuggestion(
    this.recipe, {
    this.available = const [],
    this.missing = const [],
  });
  final DocumentSnapshot<Map<String, dynamic>> recipe;
  final List<String> available, missing;
  bool get fromFridge => available.isNotEmpty || missing.isNotEmpty;
}

class AiReply {
  const AiReply(this.text, {this.recipes = const [], this.plan = const []});
  final String text;
  final List<RecipeSuggestion> recipes;

  /// Recipe ids per day when the answer is a meal plan.
  final List<List<String>> plan;
}

abstract class AiRepository {
  String newId();
  Future<List<ChatExchange>> history();
  Future<AiReply> reply(
    List<ChatMessage> conversation, {
    MealPreference preference = MealPreference.none,
  });
  Future<void> save(ChatExchange exchange);
  Future<void> clear();

  /// Loads the recipes behind saved cards, skipping recipes deleted since.
  Future<List<RecipeSuggestion>> cards(List<SavedCard> saved);
}

/// Stores the chat in users/{uid}/aiChats. Each answer keeps its recipe card
/// ids, so the latest cards come back when the chat is opened again.
abstract class FirestoreChatRepository implements AiRepository {
  FirestoreChatRepository(this.uid);
  final String uid;
  late final FirebaseFirestore _db = FirebaseFirestore.instance;
  CollectionReference<Map<String, dynamic>> get _ref =>
      _db.collection('users').doc(uid).collection('aiChats');

  @override
  String newId() => _ref.doc().id;

  @override
  Future<List<ChatExchange>> history() async {
    final snapshot = await _ref
        .orderBy('createdAt')
        .limitToLast(50)
        .get(const GetOptions(source: Source.server));
    return snapshot.docs
        .map((doc) => ChatExchange.fromMap(doc.id, doc.data()))
        .toList();
  }

  @override
  Future<void> save(ChatExchange exchange) => _ref.doc(exchange.id).set({
    ...exchange.toMap(),
    'createdAt': FieldValue.serverTimestamp(),
  });

  @override
  Future<void> clear() async {
    final snapshot = await _ref.get(const GetOptions(source: Source.server));
    for (var i = 0; i < snapshot.docs.length; i += 400) {
      final batch = _db.batch();
      for (final doc in snapshot.docs.skip(i).take(400)) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    }
  }

  @override
  Future<List<RecipeSuggestion>> cards(List<SavedCard> saved) async {
    final recipes = _db.collection('Complete-Flutter-App');
    final docs = await Future.wait([
      for (final card in saved) recipes.doc(card.recipeId).get(),
    ]);
    return [
      for (var i = 0; i < saved.length; i++)
        if (docs[i].exists)
          RecipeSuggestion(
            docs[i],
            available: saved[i].available,
            missing: saved[i].missing,
          ),
    ];
  }
}
