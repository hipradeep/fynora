import 'package:flutter/material.dart';

import 'app.dart';
import 'services/api_client.dart';

void main() {
  runApp(FynoraApp(apiClient: ApiClient()));
}
