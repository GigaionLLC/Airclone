/// Small JSON Schema validator for the 14 tool input schemas.
library;

class SchemaValidationError implements Exception {
  final String message;
  SchemaValidationError(this.message);
  @override
  String toString() => message;
}

void validateToolArguments(
  Map<String, Object?> schema,
  Map<String, Object?> arguments,
) {
  _validate(schema, arguments, 'arguments');
}

void _validate(Object? schema, Object? value, String path) {
  if (schema is! Map) return;
  final type = schema['type'];
  if (type == 'object') {
    if (value is! Map) {
      throw SchemaValidationError('$path must be an object');
    }
    final map = value;
    for (final entry in map.entries) {
      if (entry.key is! String) {
        throw SchemaValidationError('$path has a non-string key');
      }
    }
    final properties = schema['properties'];
    final props = properties is Map ? properties : const {};
    final required = schema['required'];
    if (required is List) {
      for (final name in required) {
        if (name is String && !map.containsKey(name)) {
          throw SchemaValidationError('$path.$name is required');
        }
      }
    }
    if (schema['additionalProperties'] == false) {
      for (final key in map.keys) {
        if (!props.containsKey(key)) {
          throw SchemaValidationError('$path.$key is not allowed');
        }
      }
    }
    for (final entry in map.entries) {
      final key = entry.key as String;
      final propSchema = props[key];
      if (propSchema != null) {
        _validate(propSchema, entry.value, '$path.$key');
      }
    }
  } else if (type == 'string') {
    if (value is! String) {
      throw SchemaValidationError('$path must be a string');
    }
    final enumValues = schema['enum'];
    if (enumValues is List && !enumValues.contains(value)) {
      throw SchemaValidationError('$path has an unsupported value');
    }
  } else if (type == 'integer') {
    if (value is! int) {
      throw SchemaValidationError('$path must be an integer');
    }
    final minimum = schema['minimum'];
    if (minimum is num && value < minimum) {
      throw SchemaValidationError('$path must be at least $minimum');
    }
    final maximum = schema['maximum'];
    if (maximum is num && value > maximum) {
      throw SchemaValidationError('$path must be at most $maximum');
    }
  } else if (type == 'boolean') {
    if (value is! bool) {
      throw SchemaValidationError('$path must be a boolean');
    }
  } else if (type == 'array') {
    if (value is! List) {
      throw SchemaValidationError('$path must be an array');
    }
    final minItems = schema['minItems'];
    if (minItems is num && value.length < minItems) {
      throw SchemaValidationError('$path must have at least $minItems items');
    }
    final maxItems = schema['maxItems'];
    if (maxItems is num && value.length > maxItems) {
      throw SchemaValidationError('$path must have at most $maxItems items');
    }
    final itemSchema = schema['items'];
    if (itemSchema != null) {
      for (var i = 0; i < value.length; i++) {
        _validate(itemSchema, value[i], '$path[$i]');
      }
    }
  }
}
