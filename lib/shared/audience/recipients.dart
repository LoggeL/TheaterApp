import '../../core/app_controller.dart';
import '../../core/models.dart';

/// Who a message or push goes to: everyone, or roles, production ensembles
/// and single people combined.
class Recipients {
  const Recipients({
    this.everyone = true,
    this.roleIds = const {},
    this.personIds = const {},
    this.productionIds = const {},
  });

  /// For data where no roles, plays and people at all mean everyone (events,
  /// polls, slot pools). There a selection that is not [chosen] must not be
  /// saved: it would reach everyone.
  factory Recipients.fromIds(
    Iterable<String> roleIds,
    Iterable<int> personIds,
    Iterable<String> productionIds,
  ) => Recipients(
    everyone: roleIds.isEmpty && personIds.isEmpty && productionIds.isEmpty,
    roleIds: roleIds.toSet(),
    personIds: personIds.toSet(),
    productionIds: productionIds.toSet(),
  );
  final bool everyone;
  final Set<String> roleIds, productionIds;
  final Set<int> personIds;

  bool get chosen =>
      everyone ||
      roleIds.isNotEmpty ||
      personIds.isNotEmpty ||
      productionIds.isNotEmpty;

  Recipients copyWith({
    bool? everyone,
    Set<String>? roleIds,
    Set<int>? personIds,
    Set<String>? productionIds,
  }) => Recipients(
    everyone: everyone ?? this.everyone,
    roleIds: roleIds ?? this.roleIds,
    personIds: personIds ?? this.personIds,
    productionIds: productionIds ?? this.productionIds,
  );

  List<TheaterMember> members(AppController controller) => controller
      .recipientsOf(roleIds, personIds, productionIds, everyone: everyone);

  JsonMap toJson() => {
    'audience': everyone ? 'all' : 'selected',
    'roleIds': everyone ? <String>[] : roleIds.toList(),
    'recipientPersonIds': everyone ? <int>[] : personIds.toList(),
    'productionIds': everyone ? <String>[] : productionIds.toList(),
  };
}
