import 'package:flutter/foundation.dart';

import '../../../core/app_controller.dart';

/// What the Post tab shows: everything, or one kind with what is done too.
enum PostFilter { all, unread, polls, forms, slots }

final _filters = Expando<ValueNotifier<PostFilter>>('postFilter');

/// The filter chosen in the Post tab, kept per [controller] so that links
/// from elsewhere can choose it before the tab exists.
ValueNotifier<PostFilter> postFilterOf(AppController controller) =>
    _filters[controller] ??= ValueNotifier(PostFilter.all);
