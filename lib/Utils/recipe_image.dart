
import 'dart:convert';
import 'package:flutter/material.dart';

ImageProvider<Object> recipeImage(String image) {
  final value = image.trim();

  if (value.startsWith('data:image/')) {
    final commaIndex = value.indexOf(',');

    if (commaIndex == -1 || commaIndex == value.length - 1) {
      throw const FormatException('Invalid Base64 image data');
    }

    final base64String = value.substring(commaIndex + 1);
    return MemoryImage(base64Decode(base64String));
  }

  final uri = Uri.tryParse(value);

  if (uri == null ||
      !(uri.scheme == 'http' || uri.scheme == 'https') ||
      uri.host.isEmpty) {
    throw const FormatException('Invalid image URL');
  }

  return NetworkImage(value);
}
