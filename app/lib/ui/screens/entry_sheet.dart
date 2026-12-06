import 'package:flutter/widgets.dart';

import '../../schema/entities.g.dart';
import 'add_sheet.dart';

/// Opens an existing entry for editing in the add sheet.
Future<void> showEntrySheet(BuildContext context, Entry e) => showAddSheet(context, existing: e);
