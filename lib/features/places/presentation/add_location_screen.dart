import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:svitlopata/features/places/data/models/saved_location.dart';
import 'package:svitlopata/features/places/data/queue_search_api.dart';
import 'package:svitlopata/features/places/providers/place_providers.dart';

class AddLocationScreen extends ConsumerStatefulWidget {
  const AddLocationScreen({super.key});

  @override
  ConsumerState<AddLocationScreen> createState() => _AddLocationScreenState();
}

class _AddLocationScreenState extends ConsumerState<AddLocationScreen> {
  final _nameController = TextEditingController(text: 'Дім');
  final _queryController = TextEditingController();
  final _subqueueController = TextEditingController();
  final _random = Random.secure();
  Timer? _debounce;
  CancelToken? _cancelToken;
  String? _mode;
  String _step = 'city';
  String? _cityId;
  String? _cityLabel;
  String? _streetId;
  String? _streetLabel;
  String? _houseId;
  String? _houseLabel;
  String? _selectedSubqueue;
  String? _geocodedAddress;
  List<QueueSearchResult> _results = const [];
  String? _errorMessage;
  bool _isLoading = false;
  bool _isLocating = false;
  bool _isBackgroundAddressSearch = false;
  bool _permissionDeniedForever = false;
  bool _isSaving = false;

  String? get _formattedAddress {
    if (_geocodedAddress != null) {
      return _geocodedAddress;
    }
    final parts = [
      _cityLabel,
      _streetLabel,
      _houseLabel,
    ].whereType<String>().where((part) => part.trim().isNotEmpty);
    final address = parts.join(', ');
    return address.isEmpty ? null : address;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _cancelToken?.cancel();
    _nameController.dispose();
    _queryController.dispose();
    _subqueueController.dispose();
    super.dispose();
  }

  void _onQueryChanged(String query) {
    _debounce?.cancel();
    _cancelToken?.cancel();
    if (query.trim().isEmpty) {
      setState(() {
        _results = const [];
        _errorMessage = null;
        _isLoading = false;
      });
      return;
    }

    _debounce = Timer(const Duration(milliseconds: 350), () {
      _loadResults(query.trim());
    });
  }

  Future<void> _loadResults(String query) async {
    final token = CancelToken();
    _cancelToken = token;
    final parameters = switch (_step) {
      'city' => {'city': query},
      'street' => {'cityId': _cityId!, 'street': query},
      'house' => {'cityId': _cityId!, 'streetId': _streetId!, 'house': query},
      _ => const <String, String>{},
    };

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final response = await ref
          .read(queueSearchApiProvider)
          .search(parameters, cancelToken: token);
      if (!mounted || token.isCancelled) {
        return;
      }
      setState(() {
        _results = response.results;
        _isLoading = false;
      });
    } on DioException catch (error) {
      if (!mounted || CancelToken.isCancel(error)) {
        return;
      }
      setState(() {
        _results = const [];
        _errorMessage = _readApiError(error);
        _isLoading = false;
      });
    } on FormatException {
      if (!mounted) {
        return;
      }
      setState(() {
        _results = const [];
        _errorMessage = 'Сервер повернув неочікувану відповідь. Спробуйте ще.';
        _isLoading = false;
      });
    }
  }

  Future<void> _loadSubqueues() async {
    final token = CancelToken();
    _cancelToken?.cancel();
    _cancelToken = token;
    setState(() {
      _step = 'subqueue';
      _isLoading = true;
      _errorMessage = null;
      _results = const [];
    });
    try {
      final response = await ref.read(queueSearchApiProvider).search({
        'streetId': _streetId!,
        'houseId': _houseId!,
      }, cancelToken: token);
      if (!mounted || token.isCancelled) {
        return;
      }
      setState(() {
        _results = response.results;
        _isLoading = false;
      });
    } on DioException catch (error) {
      if (!mounted || CancelToken.isCancel(error)) {
        return;
      }
      setState(() {
        _errorMessage = _readApiError(error);
        _isLoading = false;
      });
    } on FormatException {
      if (!mounted) {
        return;
      }
      setState(() {
        _errorMessage = 'Сервер повернув неочікувану відповідь. Спробуйте ще.';
        _isLoading = false;
      });
    }
  }

  Future<void> _findNearbyAddress() async {
    setState(() {
      _isLocating = true;
      _permissionDeniedForever = false;
      _errorMessage = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _setLocationError('Увімкніть геолокацію в налаштуваннях пристрою.');
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        _permissionDeniedForever = true;
        _setLocationError(
          'Доступ до місця заборонено. Дозвольте його в налаштуваннях застосунку.',
        );
        return;
      }
      if (permission == LocationPermission.denied) {
        _setLocationError('Дозвіл на місце не надано.');
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 15),
        ),
      );
      final placemarks = await Geocoding(locale: const Locale('uk', 'UA'))
          .placemarkFromCoordinates(position.latitude, position.longitude)
          .timeout(const Duration(seconds: 15));
      if (placemarks.isEmpty) {
        _setLocationError('Не вдалося визначити адресу поблизу.');
        return;
      }

      final placemark = placemarks.first;
      final city = _firstNonEmpty([
        placemark.locality,
        placemark.subAdministrativeArea,
        placemark.administrativeArea,
      ], kind: _AddressPart.city);
      final street = _firstNonEmpty([
        placemark.thoroughfare,
        placemark.street,
      ], kind: _AddressPart.street);
      final house = _firstNonEmpty([
        placemark.subThoroughfare,
        placemark.name,
      ], kind: _AddressPart.house);
      if (city == null || street == null || house == null) {
        _setLocationError(
          'Не вдалося визначити повну адресу. Спробуйте знайти її вручну.',
        );
        return;
      }

      if (!mounted) {
        return;
      }
      final action = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Знайдена адреса'),
          content: Text('$city, $street, $house'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Підправити адресу'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Відправити дані'),
            ),
          ],
        ),
      );
      if (!mounted || action == null) {
        return;
      }
      var selectedAddress = (city: city, street: street, house: house);
      if (!action) {
        final edited = await _editNearbyAddress(selectedAddress);
        if (!mounted || edited == null) {
          return;
        }
        selectedAddress = edited;
      }
      await _lookupNearbyAddress(
        selectedAddress.city,
        selectedAddress.street,
        selectedAddress.house,
      );
    } on LocationServiceDisabledException {
      _setLocationError('Увімкніть геолокацію в налаштуваннях пристрою.');
    } on PermissionDeniedException {
      _setLocationError('Дозвіл на місце не надано.');
    } on TimeoutException {
      _setLocationError('Не вдалося визначити адресу вчасно. Спробуйте ще.');
    } on PlatformException {
      _setLocationError(
        'Системі не вдалося визначити адресу. Спробуйте пошук вручну.',
      );
    } finally {
      if (mounted) {
        setState(() => _isLocating = false);
      }
    }
  }

  Future<({String city, String street, String house})?> _editNearbyAddress(
    ({String city, String street, String house}) address,
  ) async {
    return showDialog<({String city, String street, String house})>(
      context: context,
      builder: (_) => _AddressEditDialog(address: address),
    );
  }

  Future<void> _lookupNearbyAddress(
    String city,
    String street,
    String house,
  ) async {
    final token = CancelToken();
    _cancelToken?.cancel();
    _cancelToken = token;
    setState(() {
      _mode = 'search';
      _step = 'city';
      _isLoading = true;
      _isBackgroundAddressSearch = true;
      _errorMessage = null;
      _cityId = null;
      _cityLabel = null;
      _streetId = null;
      _streetLabel = null;
      _houseId = null;
      _houseLabel = null;
      _selectedSubqueue = null;
      _cityLabel = city;
      _streetLabel = street;
      _houseLabel = house;
      _geocodedAddress = '$city, $street, $house';
      _queryController.clear();
    });
    try {
      final cityResponse = await ref.read(queueSearchApiProvider).search({
        'city': city,
      }, cancelToken: token);
      if (!mounted || token.isCancelled) {
        return;
      }
      final cityResult = _matchAddress(cityResponse.results, city) ??
          (cityResponse.results.length == 1 ? cityResponse.results.single : null);
      if (cityResult == null) {
        _setSearchFallback('city', city, cityResponse.results);
        return;
      }

      final streetResponse = await ref.read(queueSearchApiProvider).search({
        'cityId': cityResult.id,
        'street': street,
      }, cancelToken: token);
      if (!mounted || token.isCancelled) {
        return;
      }
      final streetResult = _matchAddress(streetResponse.results, street) ??
          (streetResponse.results.length == 1
              ? streetResponse.results.single
              : null);
      if (streetResult == null) {
        setState(() {
          _cityId = cityResult.id;
          _cityLabel = cityResult.label;
        });
        _setSearchFallback('street', street, streetResponse.results);
        return;
      }

      final houseResponse = await ref.read(queueSearchApiProvider).search({
        'cityId': cityResult.id,
        'streetId': streetResult.id,
        'house': house,
      }, cancelToken: token);
      if (!mounted || token.isCancelled) {
        return;
      }
      final houseResult = _matchAddress(
        houseResponse.results,
        house,
        matchId: true,
      ) ??
          (houseResponse.results.length == 1
              ? houseResponse.results.single
              : null);
      if (houseResult == null) {
        setState(() {
          _cityId = cityResult.id;
          _cityLabel = cityResult.label;
          _streetId = streetResult.id;
          _streetLabel = streetResult.label;
        });
        _setSearchFallback('house', house, houseResponse.results);
        return;
      }

      final subqueueResponse = await ref.read(queueSearchApiProvider).search({
        'streetId': streetResult.id,
        'houseId': houseResult.id,
      }, cancelToken: token);
      if (!mounted || token.isCancelled) {
        return;
      }
      final subqueues = subqueueResponse.results
          .expand(
            (result) =>
                result.subqueues.isNotEmpty ? result.subqueues : [result.id],
          )
          .where(_isValidSubqueue)
          .toSet()
          .toList(growable: false);
      setState(() {
        _cityId = cityResult.id;
        _cityLabel = cityResult.label;
        _streetId = streetResult.id;
        _streetLabel = streetResult.label;
        _houseId = houseResult.id;
        _houseLabel = houseResult.label;
        _step = 'subqueue';
        _results = subqueueResponse.results;
        _isBackgroundAddressSearch = false;
        _selectedSubqueue = subqueues.length == 1 ? subqueues.single : null;
        _queryController.clear();
        _isLoading = false;
        if (subqueues.isEmpty) {
          _errorMessage = 'Для цієї адреси ХОЕ не визначило підчергу.';
        }
        if (_nameController.text == 'Дім') {
          _nameController.text = houseResult.label;
        }
      });
    } on DioException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _isLoading = false;
        _isBackgroundAddressSearch = false;
        _errorMessage = _readApiError(error);
      });
    } on FormatException {
      if (!mounted) {
        return;
      }
      setState(() {
        _isLoading = false;
        _isBackgroundAddressSearch = false;
        _errorMessage = 'Сервер повернув неочікувану відповідь.';
      });
    }
  }

  void _setSearchFallback(
    String step,
    String query,
    List<QueueSearchResult> results,
  ) {
    setState(() {
      _step = step;
      _isBackgroundAddressSearch = false;
      _geocodedAddress = null;
      _queryController.text = query;
      _results = results;
      _isLoading = false;
      _errorMessage = results.isEmpty
          ? 'Адресу не вдалося зіставити. Уточніть пошук вручну.'
          : null;
    });
  }

  void _setLocationError(String message) {
    if (mounted) {
      setState(() => _errorMessage = message);
    }
  }

  Future<void> _retrySearch() async {
    if (_step == 'subqueue') {
      await _loadSubqueues();
    } else {
      await _loadResults(_queryController.text.trim());
    }
  }

  void _selectResult(QueueSearchResult result) {
    final selectedHouse = _step == 'house';
    setState(() {
      _results = const [];
      _queryController.clear();
      _errorMessage = null;
      switch (_step) {
        case 'city':
          _cityId = result.id;
          _cityLabel = result.label;
          _step = 'street';
        case 'street':
          _streetId = result.id;
          _streetLabel = result.label;
          _step = 'house';
        case 'house':
          _houseId = result.id;
          _houseLabel = result.label;
          _step = 'subqueue';
      }
    });
    if (selectedHouse) {
      unawaited(_loadSubqueues());
    }
  }

  void _selectSubqueue(String subqueue) {
    setState(() {
      _selectedSubqueue = subqueue;
      if (_nameController.text == 'Дім') {
        _nameController.text = _houseLabel ?? 'Місце';
      }
    });
  }

  void _goBackStep() {
    setState(() {
      _results = const [];
      _errorMessage = null;
      _selectedSubqueue = null;
      _queryController.clear();
      switch (_step) {
        case 'subqueue':
          _step = 'house';
        case 'house':
          _houseId = null;
          _houseLabel = null;
          _step = 'street';
        case 'street':
          _streetId = null;
          _streetLabel = null;
          _step = 'city';
      }
    });
  }

  void _save(String subqueue) {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _showMessage('Вкажіть назву місця.');
      return;
    }
    if (!_isValidSubqueue(subqueue)) {
      _showMessage('Введіть підчергу від 1.1 до 6.2 або 0.');
      return;
    }
    setState(() => _isSaving = true);
    final location = SavedLocation(
      id: '${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32)}',
      name: name,
      subqueue: subqueue,
      isPrimary: false,
      address: _mode == 'search' ? _formattedAddress : null,
    );
    if (mounted) {
      Navigator.of(context).pop(location);
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Додати місце'),
        leading: IconButton(
          tooltip: 'Назад',
          onPressed: () {
            if (_mode != null) {
              setState(() {
                _mode = null;
                _step = 'city';
                _selectedSubqueue = null;
              });
            } else {
              Navigator.of(context).pop();
            }
          },
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            Text(
              'Оберіть спосіб додавання',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              'Адреса зберігається лише на цьому пристрої.',
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 20),
            if (_mode == null) ...[
              _ChoiceCard(
                icon: Icons.my_location_rounded,
                title: _isLocating ? 'Визначаємо адресу…' : 'Знайти біля мене',
                subtitle: 'Одноразово визначити приблизну адресу',
                onTap: _isLocating
                    ? null
                    : () => unawaited(_findNearbyAddress()),
              ),
              const SizedBox(height: 18),
              _ChoiceCard(
                icon: Icons.search_rounded,
                title: 'Знайти за адресою',
                subtitle: 'Місто → вулиця → будинок → підчерга',
                onTap: () => setState(() {
                  _mode = 'search';
                  _geocodedAddress = null;
                }),
              ),
              const SizedBox(height: 18),
              _ChoiceCard(
                icon: Icons.tune_rounded,
                title: 'Ввести підчергу вручну',
                subtitle: 'Наприклад, 2.1 або 6.2',
                onTap: () => setState(() => _mode = 'manual'),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _errorMessage!,
                          style: TextStyle(color: colors.error),
                        ),
                        if (_permissionDeniedForever)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: Geolocator.openAppSettings,
                              child: const Text('Налаштування застосунку'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ] else if (_mode == 'manual') ...[
              TextField(
                key: const Key('manual-subqueue-field'),
                controller: _subqueueController,
                decoration: const InputDecoration(
                  labelText: 'Підчерга',
                  hintText: '1.1–6.2 або 0',
                  border: OutlineInputBorder(),
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 14),
              _NameField(controller: _nameController),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: _isSaving
                    ? null
                    : () => _save(_subqueueController.text.trim()),
                icon: const Icon(Icons.add_location_alt_outlined),
                label: const Text('Зберегти місце'),
              ),
            ] else ...[
              if (_isBackgroundAddressSearch) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
                const SizedBox(height: 12),
                Text(
                  'Автоматично шукаємо підчергу для адреси',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 10),
              ] else ...[
                _SearchProgress(step: _step),
                const SizedBox(height: 16),
              ],
              if (_isBackgroundAddressSearch)
                _AddressSummary(
                  city: _cityLabel!,
                  street: _streetLabel!,
                  house: _houseLabel!,
                )
              else if (_step != 'subqueue')
                TextField(
                  controller: _queryController,
                  autofocus: true,
                  onChanged: _onQueryChanged,
                  decoration: InputDecoration(
                    labelText: switch (_step) {
                      'city' => 'Населений пункт',
                      'street' => 'Вулиця',
                      _ => 'Номер будинку',
                    },
                    hintText: switch (_step) {
                      'city' => 'Наприклад, Хмельницький',
                      'street' => 'Почніть вводити назву',
                      _ => 'Наприклад, 12 або 12А',
                    },
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                  ),
                )
              else
                _AddressSummary(
                  city: _cityLabel!,
                  street: _streetLabel!,
                  house: _houseLabel!,
                ),
              if (_step != 'city')
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _goBackStep,
                    icon: const Icon(Icons.arrow_back, size: 18),
                    label: const Text('Попередній крок'),
                  ),
                ),
              if (_isLoading)
                const Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_errorMessage != null)
                _SearchError(message: _errorMessage!, onRetry: _retrySearch)
              else if (_results.isNotEmpty)
                ..._results.map((result) {
                  if (_step == 'subqueue') {
                    final candidates = result.subqueues.isNotEmpty
                        ? result.subqueues
                        : [result.id];
                    return RadioGroup<String>(
                      groupValue: _selectedSubqueue,
                      onChanged: (value) {
                        if (value != null) {
                          _selectSubqueue(value);
                        }
                      },
                      child: Column(
                        children: candidates.map((subqueue) {
                          final isDefined = _isValidSubqueue(subqueue);
                          return Card(
                            child: RadioListTile<String>(
                              value: subqueue,
                              title: Text(
                                isDefined
                                    ? 'Підчерга $subqueue'
                                    : 'Чергу не визначено',
                              ),
                              subtitle: isDefined
                                  ? null
                                  : const Text(
                                      'Графік і погодинні нагадування недоступні.',
                                    ),
                            ),
                          );
                        }).toList(),
                      ),
                    );
                  }
                  return Card(
                    child: ListTile(
                      title: Text(result.label),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _selectResult(result),
                    ),
                  );
                })
              else if (_step == 'subqueue' && !_isLoading)
                Text(
                  'Для цієї адреси не знайдено підчергу.',
                  style: TextStyle(color: colors.onSurfaceVariant),
                )
              else if (_queryController.text.trim().isNotEmpty)
                Text(
                  'Нічого не знайдено. Перевірте запит або спробуйте інше написання.',
                  style: TextStyle(color: colors.onSurfaceVariant),
                ),
              if (_selectedSubqueue != null) ...[
                const SizedBox(height: 12),
                _NameField(controller: _nameController),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _isSaving ? null : () => _save(_selectedSubqueue!),
                  icon: const Icon(Icons.check),
                  label: const Text('Зберегти місце'),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 18,
          vertical: 10,
        ),
        leading: CircleAvatar(
          backgroundColor: colors.primary.withValues(alpha: 0.15),
          child: Icon(icon, color: colors.primary),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle),
        trailing: onTap == null
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}

class _AddressEditDialog extends StatefulWidget {
  const _AddressEditDialog({required this.address});

  final ({String city, String street, String house}) address;

  @override
  State<_AddressEditDialog> createState() => _AddressEditDialogState();
}

class _AddressEditDialogState extends State<_AddressEditDialog> {
  late final TextEditingController _cityController;
  late final TextEditingController _streetController;
  late final TextEditingController _houseController;

  @override
  void initState() {
    super.initState();
    _cityController = TextEditingController(text: widget.address.city);
    _streetController = TextEditingController(text: widget.address.street);
    _houseController = TextEditingController(text: widget.address.house);
  }

  @override
  void dispose() {
    _cityController.dispose();
    _streetController.dispose();
    _houseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Перевірте адресу'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _cityController,
          decoration: const InputDecoration(labelText: 'Місто'),
        ),
        TextField(
          controller: _streetController,
          decoration: const InputDecoration(labelText: 'Вулиця'),
        ),
        TextField(
          controller: _houseController,
          decoration: const InputDecoration(labelText: 'Будинок'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Скасувати'),
      ),
      FilledButton(
        onPressed: () {
          final city = _cleanAddressField(
            _cityController.text,
            _AddressPart.city,
          );
          final street = _cleanAddressField(
            _streetController.text,
            _AddressPart.street,
          );
          final house = _cleanAddressField(
            _houseController.text,
            _AddressPart.house,
          );
          if (city.isEmpty || street.isEmpty || house.isEmpty) {
            return;
          }
          Navigator.pop(context, (
            city: city,
            street: street,
            house: house,
          ));
        },
        child: const Text('Знайти підчергу'),
      ),
    ],
  );
}

class _NameField extends StatelessWidget {
  const _NameField({required this.controller});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    textCapitalization: TextCapitalization.sentences,
    decoration: const InputDecoration(
      labelText: 'Назва місця',
      hintText: 'Дім, Робота…',
      border: OutlineInputBorder(),
    ),
  );
}

class _SearchProgress extends StatelessWidget {
  const _SearchProgress({required this.step});

  final String step;

  @override
  Widget build(BuildContext context) {
    final (label, index) = switch (step) {
      'city' => ('Місто', 1),
      'street' => ('Вулиця', 2),
      'house' => ('Будинок', 3),
      _ => ('Підчерга', 4),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Крок $index із 4 · $label'),
        const SizedBox(height: 8),
        LinearProgressIndicator(value: index / 4),
      ],
    );
  }
}

class _AddressSummary extends StatelessWidget {
  const _AddressSummary({
    required this.city,
    required this.street,
    required this.house,
  });

  final String city;
  final String street;
  final String house;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: const Icon(Icons.location_on_outlined),
      title: Text('$street, $house'),
      subtitle: Text(city),
    ),
  );
}

class _SearchError extends StatelessWidget {
  const _SearchError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: const Icon(Icons.wifi_off_rounded),
      title: Text(message),
      trailing: IconButton(
        tooltip: 'Повторити',
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
      ),
    ),
  );
}

String _readApiError(DioException error) {
  final data = error.response?.data;
  if (data is Map<String, dynamic>) {
    final code = data['code'];
    if (code is String) {
      return switch (code) {
        'UPSTREAM_TIMEOUT' => 'Джерело ХОЕ довго не відповідає. Спробуйте ще.',
        'UPSTREAM_UNAVAILABLE' => 'Дані ХОЕ тимчасово недоступні. Спробуйте ще.',
        'UPSTREAM_HTTP_ERROR' => 'ХОЕ тимчасово не відповідає. Спробуйте ще.',
        'UPSTREAM_INVALID_RESPONSE' => 'Сервер отримав неочікувані дані від ХОЕ.',
        'INTERNAL_ERROR' => 'Сталася тимчасова помилка. Спробуйте ще.',
        _ => data['error'] is String
            ? data['error'] as String
            : 'Не вдалося виконати пошук. Спробуйте ще раз.',
      };
    }
    if (data['error'] is String) {
      return data['error'] as String;
    }
  }
  if (error.type == DioExceptionType.connectionError ||
      error.type == DioExceptionType.connectionTimeout ||
      error.type == DioExceptionType.receiveTimeout) {
    return 'Не вдалося з’єднатися. Перевірте інтернет і спробуйте ще.';
  }
  return 'Не вдалося виконати пошук. Спробуйте ще раз.';
}

bool _isValidSubqueue(String value) =>
    value == '0' || RegExp(r'^[1-6]\.[12]$').hasMatch(value);

enum _AddressPart { city, street, house }

String? _firstNonEmpty(List<String?> candidates, {required _AddressPart kind}) {
  for (final candidate in candidates) {
    final value = _cleanAddressField(candidate ?? '', kind);
    if (value.isNotEmpty) {
      return value;
    }
  }
  return null;
}

String _cleanAddressField(String value, _AddressPart kind) {
  final prefix = switch (kind) {
    _AddressPart.city => r'^(?:(?:місто|м\.?|населений\s+пункт)\s*)+',
    _AddressPart.street =>
      r'^(?:(?:вулиця|вул\.?|улица|ул\.?|проспект|просп\.?|'
          r'провулок|пров\.?|бульвар|бул\.?|площа|пл\.?|набережна|'
          r'шосе|узвіз|проїзд)\s*)+',
    _AddressPart.house => r'^(?:(?:будинок|буд\.?|№|#)\s*)+',
  };
  var cleaned = value.trim().replaceAll(
    RegExp(prefix, caseSensitive: false),
    '',
  );
  if (kind == _AddressPart.street) {
    cleaned = cleaned.replaceAll(
      RegExp(
        r'\s+(?:вулиця|вул\.?|улица|ул\.?|проспект|просп\.?|'
        r'провулок|пров\.?|бульвар|бул\.?|площа|пл\.?)$',
        caseSensitive: false,
      ),
      '',
    );
  }
  return cleaned.trim();
}

QueueSearchResult? _matchAddress(
  List<QueueSearchResult> results,
  String expected, {
  bool matchId = false,
}) {
  final normalizedExpected = _normalizeAddressPart(expected);
  for (final result in results) {
    if (matchId && result.id == expected) {
      return result;
    }
    final normalizedLabel = _normalizeAddressPart(result.label);
    if (matchId) {
      if (normalizedLabel == normalizedExpected ||
          normalizedLabel.endsWith(normalizedExpected)) {
        return result;
      }
    } else if (normalizedLabel.contains(normalizedExpected)) {
      return result;
    }
  }
  return null;
}

String _normalizeAddressPart(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^0-9a-zа-яіїєґ]+'), '');
