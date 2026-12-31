import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import '../lib/services/michael_update_download.dart';

void main() {
  test('resume files are created beside the destination in writable app storage', () async {
    final root = await Directory.systemTemp.createTemp('michael-updater-');
    addTearDown(() => root.delete(recursive: true));
    final staging = Directory('${root.path}/michael-staging');
    await staging.create(recursive: true);
    final destination = File('${staging.path}/michael-update.mdel');

    final partial = MichaelUpdateDownload.partialFileFor(destination);
    final state = MichaelUpdateDownload.stateFileFor(destination);
    final temporaryState = MichaelUpdateDownload.temporaryStateFileFor(state);

    expect(partial.path, '${destination.path}.part');
    expect(state.path, '${destination.path}.part.json');
    expect(temporaryState.path, '${state.path}.new');
    expect(partial.parent.path, staging.path);
    expect(state.parent.path, staging.path);

    await partial.writeAsBytes([1, 2, 3]);
    await state.writeAsString('{"offset":3}');
    await temporaryState.writeAsString('{"offset":4}');
    expect(await partial.readAsBytes(), [1, 2, 3]);
    expect(await state.readAsString(), '{"offset":3}');
    expect(await temporaryState.readAsString(), '{"offset":4}');
  });
}