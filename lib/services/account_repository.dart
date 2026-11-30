import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class Account {
  const Account(this.uid, this.email);
  final String uid;
  final String email;
}

class Profile {
  const Profile({
    required this.name,
    required this.username,
    required this.role,
  });
  final String name;
  final String username;
  final String role;
}

final usernamePattern = RegExp(r'^[a-z0-9_]{3,20}$');
String normalizeUsername(String value) => value.trim().toLowerCase();

abstract class AccountRepository {
  Account? get current;
  Stream<Account?> get changes;
  Future<void> signIn(String login, String password);
  Future<void> signUp({
    required String name,
    required String username,
    required String email,
    required String password,
  });
  Future<Profile> loadProfile(Account account);
  Future<void> saveName(Account account, String name);
  Future<void> signOut();

  /// Sends a password reset email for an email address or username.
  Future<void> resetPassword(String login);

  /// Deletes the account and every document it owns, after checking the
  /// password again.
  Future<void> deleteAccount(Account account, String password);
}

class FirebaseAccountRepository implements AccountRepository {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  Account? _from(User? user) => user == null || user.isAnonymous
      ? null
      : Account(user.uid, user.email ?? '');

  @override
  Account? get current => _from(_auth.currentUser);

  @override
  Stream<Account?> get changes async* {
    if (_auth.currentUser?.isAnonymous ?? false) await _auth.signOut();
    yield* _auth.authStateChanges().map(_from);
  }

  @override
  Future<void> signIn(String login, String password) async {
    var email = login.trim();
    if (!email.contains('@')) {
      final doc = await _db
          .collection('usernames')
          .doc(normalizeUsername(email))
          .get(const GetOptions(source: Source.server));
      final stored = doc.data()?['email'];
      if (stored is! String) {
        throw FirebaseAuthException(code: 'invalid-credential');
      }
      email = stored;
    }
    await _auth.signInWithEmailAndPassword(email: email, password: password);
  }

  @override
  Future<void> signUp({
    required String name,
    required String username,
    required String email,
    required String password,
  }) async {
    final handle = normalizeUsername(username);
    final taken = await _db
        .collection('usernames')
        .doc(handle)
        .get(const GetOptions(source: Source.server));
    if (taken.exists) {
      throw FirebaseException(plugin: 'app', code: 'username-taken');
    }
    final credential = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final user = credential.user!;
    final batch = _db.batch()
      ..set(_db.collection('users').doc(user.uid), {
        'name': name.trim(),
        'email': user.email,
        'username': handle,
        'role': 'user',
        'createdAt': FieldValue.serverTimestamp(),
      })
      ..set(_db.collection('usernames').doc(handle), {
        'uid': user.uid,
        'email': user.email,
      });
    try {
      await batch.commit();
    } catch (_) {
      await user.delete();
      rethrow;
    }
  }

  @override
  Future<Profile> loadProfile(Account account) async {
    final doc = await _db
        .collection('users')
        .doc(account.uid)
        .get(const GetOptions(source: Source.server));
    final data = doc.data() ?? const <String, dynamic>{};
    return Profile(
      name: data['name'] as String? ?? '',
      username: data['username'] as String? ?? '',
      role: data['role'] as String? ?? 'user',
    );
  }

  @override
  Future<void> saveName(Account account, String name) => _db
      .collection('users')
      .doc(account.uid)
      .update({'name': name, 'updatedAt': FieldValue.serverTimestamp()});

  @override
  Future<void> signOut() => _auth.signOut();

  @override
  Future<void> resetPassword(String login) async {
    var email = login.trim();
    if (!email.contains('@')) {
      final doc = await _db
          .collection('usernames')
          .doc(normalizeUsername(email))
          .get(const GetOptions(source: Source.server));
      final stored = doc.data()?['email'];
      // An unknown username gets the same answer as a known one, so the
      // screen does not reveal which accounts exist.
      if (stored is! String) return;
      email = stored;
    }
    try {
      await _auth.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (error) {
      if (error.code != 'user-not-found') rethrow;
    }
  }

  @override
  Future<void> deleteAccount(Account account, String password) async {
    final user = _auth.currentUser;
    if (user == null || user.uid != account.uid) {
      throw FirebaseAuthException(code: 'user-not-found');
    }
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: account.email, password: password),
    );
    final profile = _db.collection('users').doc(account.uid);
    for (final module in [
      'favorites',
      'fridge',
      'stockOperations',
      'collections',
      'aiChats',
    ]) {
      final docs = (await profile.collection(module).get()).docs;
      for (var i = 0; i < docs.length; i += 400) {
        final batch = _db.batch();
        for (final doc in docs.skip(i).take(400)) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
    }
    final username = (await profile.get()).data()?['username'];
    final batch = _db.batch()..delete(profile);
    if (username is String && username.isNotEmpty) {
      batch.delete(_db.collection('usernames').doc(username));
    }
    await batch.commit();
    await user.delete();
  }
}
