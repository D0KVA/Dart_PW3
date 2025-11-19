import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'dart:isolate';
import 'dart:math';

class PlayerStats {
  String name;
  int gamesPlayed;
  int wins;
  int losses;
  
  PlayerStats(this.name, {this.gamesPlayed = 0, this.wins = 0, this.losses = 0});
  
  Map<String, dynamic> toJson() => {
    'name': name,
    'gamesPlayed': gamesPlayed,
    'wins': wins,
    'losses': losses,
  };
  
  factory PlayerStats.fromJson(Map<String, dynamic> json) {
    return PlayerStats(
      json['name'],
      gamesPlayed: json['gamesPlayed'] ?? 0,
      wins: json['wins'] ?? 0,
      losses: json['losses'] ?? 0,
    );
  }
  
  void addWin() {
    gamesPlayed++;
    wins++;
  }
  
  void addLoss() {
    gamesPlayed++;
    losses++;
  }
  
  @override
  String toString() {
    return '$name: $gamesPlayed игр, $wins побед, $losses поражений';
  }
}

class GameData {
  String player1;
  String player2;
  Map<String, dynamic> player1Stats = {};
  Map<String, dynamic> player2Stats = {};
  List<Map<String, dynamic>> moves = [];
  
  GameData(this.player1, this.player2);
  
  Map<String, dynamic> toJson() => {
    'player1': player1,
    'player2': player2,
    'player1Stats': player1Stats,
    'player2Stats': player2Stats,
    'moves': moves,
  };
}

class GameLogger {
  static final GameLogger _instance = GameLogger._internal();
  late File _logFile;
  
  factory GameLogger() {
    return _instance;
  }
  
  GameLogger._internal() {
    _init();
  }
  
  Future<void> _init() async {
    final directory = await _getAppDirectory();
    _logFile = File('${directory.path}/battleship_log.txt');
    
    await _writeToLog('\n' + '='*50);
    await _writeToLog('Новая игровая сессия: ${DateTime.now()}');
    await _writeToLog('='*50);
  }
  
  Future<void> logAction(String player, String action, String result) async {
    final message = '${DateTime.now().toString().substring(11, 19)} - $player: $action, результат: $result';
    await _writeToLog(message);
  }
  
  Future<void> logError(String player, String action, String error) async {
    final message = '${DateTime.now().toString().substring(11, 19)} - ОШИБКА: $player пытался $action, вызвана ошибка: "$error"';
    await _writeToLog('!!! $message');
  }
  
  Future<void> _writeToLog(String message) async {
    try {
      await _logFile.writeAsString('$message\n', mode: FileMode.append);
    } catch (e) {
      stderr.writeln('Ошибка записи в лог: $e');
    }
  }
  
  Future<void> clearLog() async {
    try {
      await _logFile.writeAsString(''); 
      print('Лог-файл очищен');
    } catch (e) {
      stderr.writeln('Ошибка очистки лога: $e');
    }
  }
  
  Future<void> deleteLog() async {
    try {
      if (await _logFile.exists()) {
        await _logFile.delete();
        print('Лог-файл удален');
      }
    } catch (e) {
      stderr.writeln('Ошибка удаления лога: $e');
    }
  }
  
  static Future<Directory> _getAppDirectory() async {
    final directory = Directory.current;
    final dataDir = Directory('${directory.path}/game_data');
    if (!await dataDir.exists()) {
      await dataDir.create(recursive: true);
    }
    return dataDir;
  }
}

class FileIsolate {
  static Future<void> _fileIsolate(SendPort sendPort) async {
    final receivePort = ReceivePort();
    sendPort.send(receivePort.sendPort);
    
    await for (final message in receivePort) {
      final Map<String, dynamic> data = message[0];
      final SendPort replyPort = message[1];
      
      try {
        switch (data['type']) {
          case 'savePlayerStats':
            await _savePlayerStats(data['stats']);
            replyPort.send({'success': true});
            break;
          case 'loadPlayerStats':
            final stats = await _loadPlayerStats(data['name']);
            replyPort.send({'success': true, 'stats': stats});
            break;
          case 'saveGameData':
            await _saveGameData(data['gameData']);
            replyPort.send({'success': true});
            break;
          case 'clearGameData':
            await _clearGameData();
            replyPort.send({'success': true});
            break;
          case 'clearLogFile': 
            await _clearLogFile();
            replyPort.send({'success': true});
            break;
          case 'deleteLogFile': 
            await _deleteLogFile();
            replyPort.send({'success': true});
            break;
        }
      } catch (e) {
        replyPort.send({'success': false, 'error': e.toString()});
      }
    }
  }
  
  static Future<void> _savePlayerStats(PlayerStats stats) async {
    final directory = await GameLogger._getAppDirectory();
    final file = File('${directory.path}/player_${stats.name}.json');
    await file.writeAsString(jsonEncode(stats.toJson()));
  }
  
  static Future<PlayerStats?> _loadPlayerStats(String name) async {
    try {
      final directory = await GameLogger._getAppDirectory();
      final file = File('${directory.path}/player_$name.json');
      if (await file.exists()) {
        final content = await file.readAsString();
        final json = jsonDecode(content);
        return PlayerStats.fromJson(json);
      }
    } catch (e) {
      print('Ошибка загрузки статистики для $name: $e');
    }
    return null;
  }
  
  static Future<void> _saveGameData(GameData gameData) async {
    final directory = await GameLogger._getAppDirectory();
    final file = File('${directory.path}/current_game.json');
    await file.writeAsString(jsonEncode(gameData.toJson()));
  }
  
  static Future<void> _clearGameData() async {
    final directory = await GameLogger._getAppDirectory();
    final file = File('${directory.path}/current_game.json');
    if (await file.exists()) {
      await file.delete(); 
    }
  }
  
  static Future<void> _clearLogFile() async {
    final directory = await GameLogger._getAppDirectory();
    final file = File('${directory.path}/battleship_log.txt');
    if (await file.exists()) {
      await file.writeAsString('');
    }
  }
  
  static Future<void> _deleteLogFile() async {
    final directory = await GameLogger._getAppDirectory();
    final file = File('${directory.path}/battleship_log.txt');
    if (await file.exists()) {
      await file.delete(); 
    }
  }
  
  static Future<SendPort> startFileIsolate() async {
    final receivePort = ReceivePort();
    await Isolate.spawn(_fileIsolate, receivePort.sendPort);
    return await receivePort.first;
  }
}

class FileManager {
  late SendPort _fileIsolateSendPort;
  
  FileManager() {
    _init();
  }
  
  Future<void> _init() async {
    _fileIsolateSendPort = await FileIsolate.startFileIsolate();
  }
  
  Future<PlayerStats> loadOrCreatePlayerStats(String name) async {
    final receivePort = ReceivePort();
    _fileIsolateSendPort.send([
      {'type': 'loadPlayerStats', 'name': name},
      receivePort.sendPort
    ]);
    
    final response = await receivePort.first;
    if (response['success']) {
      return response['stats'] ?? PlayerStats(name);
    } else {
      throw Exception('Ошибка загрузки статистики: ${response['error']}');
    }
  }
  
  Future<void> savePlayerStats(PlayerStats stats) async {
    final receivePort = ReceivePort();
    _fileIsolateSendPort.send([
      {'type': 'savePlayerStats', 'stats': stats},
      receivePort.sendPort
    ]);
    
    final response = await receivePort.first;
    if (!response['success']) {
      throw Exception('Ошибка сохранения статистики: ${response['error']}');
    }
  }
  
  Future<void> saveGameData(GameData gameData) async {
    final receivePort = ReceivePort();
    _fileIsolateSendPort.send([
      {'type': 'saveGameData', 'gameData': gameData},
      receivePort.sendPort
    ]);
    
    final response = await receivePort.first;
    if (!response['success']) {
      throw Exception('Ошибка сохранения данных игры: ${response['error']}');
    }
  }
  
  Future<void> clearGameData() async {
    final receivePort = ReceivePort();
    _fileIsolateSendPort.send([
      {'type': 'clearGameData'},
      receivePort.sendPort
    ]);
    
    final response = await receivePort.first;
    if (!response['success']) {
      throw Exception('Ошибка очистки данных игры: ${response['error']}');
    }
  }
  
  Future<void> clearLogFile() async {
    final receivePort = ReceivePort();
    _fileIsolateSendPort.send([
      {'type': 'clearLogFile'},
      receivePort.sendPort
    ]);
    
    final response = await receivePort.first;
    if (!response['success']) {
      throw Exception('Ошибка очистки лог-файла: ${response['error']}');
    }
  }
  
  Future<void> deleteLogFile() async {
    final receivePort = ReceivePort();
    _fileIsolateSendPort.send([
      {'type': 'deleteLogFile'},
      receivePort.sendPort
    ]);
    
    final response = await receivePort.first;
    if (!response['success']) {
      throw Exception('Ошибка удаления лог-файла: ${response['error']}');
    }
  }
}

class Ship {
  String name;
  int size;
  List<List<int>> positions;
  bool isHorizontal;
  int hits;
  
  Ship(this.name, this.size)
      : positions = [],
        isHorizontal = true,
        hits = 0;
  
  bool isSunk() => hits >= size;
}

class Board {
  int size;
  List<List<String>> grid;
  List<Ship> ships;
  
  Board(this.size)
      : grid = List.generate(size, (_) => List.filled(size, '.')),
        ships = [];
  
  void display({bool showShips = true, bool showMyShips = false}) {
    print('  ' + List.generate(size, (i) => '${i + 1}'.padLeft(2)).join(' '));
    for (int y = 0; y < size; y++) {
      String row = '${String.fromCharCode(65 + y)} ';
      for (int x = 0; x < size; x++) {
        String cell = grid[y][x];
        if (!showShips && cell == 'S' && !showMyShips) {
          cell = '.';
        }
        row += cell.padLeft(2);
      }
      print(row);
    }
  }

  Future<bool> placeShip(Ship ship, int x, int y, bool horizontal) async {
    ship.isHorizontal = horizontal;
    ship.positions.clear();
    
    for (int i = 0; i < ship.size; i++) {
      int nx = horizontal ? x + i : x;
      int ny = horizontal ? y : y + i;
      if (nx >= size || ny >= size || grid[ny][nx] != '.') {
        await GameLogger().logError(
          'Система', 
          'разместить корабль на ($x, $y)', 
          'Поле уже занято кораблем'
        );
        return false;
      }
      ship.positions.add([nx, ny]);
    }
    
    for (var pos in ship.positions) {
      grid[pos[1]][pos[0]] = 'S';
    }
    ships.add(ship);
    return true;
  }
  
  Future<String> attack(int x, int y, String playerName) async {
    if (x < 0 || x >= size || y < 0 || y >= size) {
      await GameLogger().logError(
        playerName,
        'атаковать координаты ($x, $y)',
        'Неверные координаты'
      );
      return 'Неверные координаты';
    }
    
    if (grid[y][x] == 'X' || grid[y][x] == 'O') {
      await GameLogger().logError(
        playerName,
        'атаковать координаты ($x, $y)',
        'Уже атаковано'
      );
      return 'Уже атаковано';
    }
    
    if (grid[y][x] == 'S') {
      grid[y][x] = 'X';
      for (var ship in ships) {
        if (ship.positions.any((pos) => pos[0] == x && pos[1] == y)) {
          ship.hits++;
          final result = ship.isSunk() ? 'Потоплен!' : 'Попадание!';
          await GameLogger().logAction(
            playerName,
            'атака на ${String.fromCharCode(65 + y)}${x + 1}',
            result
          );
          return result;
        }
      }
    } else {
      grid[y][x] = 'O';
      await GameLogger().logAction(
        playerName,
        'атака на ${String.fromCharCode(65 + y)}${x + 1}',
        'Промах'
      );
      return 'Промах!';
    }
    return '';
  }
  
  bool allSunk() => ships.every((ship) => ship.isSunk());
  
  int get hits => grid.expand((row) => row).where((cell) => cell == 'X').length;
  int get misses => grid.expand((row) => row).where((cell) => cell == 'O').length;
  int get sunkShips => ships.where((ship) => ship.isSunk()).length;
  int get damagedShips => ships.where((ship) => ship.hits > 0 && !ship.isSunk()).length;
  int get intactShips => ships.where((ship) => ship.hits == 0).length;
}

class Player {
  String name;
  Board board;
  late PlayerStats stats;
  final FileManager fileManager;
  
  Player(this.name, int boardSize, this.fileManager) : board = Board(boardSize) {
    _loadStats();
  }
  
  Future<void> _loadStats() async {
    stats = await fileManager.loadOrCreatePlayerStats(name);
  }
  
  Future<List<int>> inputCoords() async {
    while (true) {
      stdout.write('Введите координаты (например, A1): ');
      String input = stdin.readLineSync()!.toUpperCase().trim();
      if (input.length < 2) continue;
      int y = input.codeUnitAt(0) - 65;
      int x = int.tryParse(input.substring(1)) ?? -1;
      x--;
      if (x >= 0 && x < board.size && y >= 0 && y < board.size) return [x, y];
      print('Неверный ввод! Используйте формат A1, B2 и т.д.');
    }
  }
  
  Future<void> placeShips(List<int> shipSizes) async {
    for (int s in shipSizes) {
      Ship ship = Ship('Корабль размером $s', s);
      while (true) {
        print('\n$name, размещайте корабль размером $s:');
        board.display(showShips: true, showMyShips: true);
        var coords = await inputCoords();
        int x = coords[0], y = coords[1];
        stdout.write('Горизонтально? (y/n): ');
        bool horizontal = stdin.readLineSync()!.toLowerCase() == 'y';
        
        bool success = await board.placeShip(ship, x, y, horizontal);
        if (success) break;
        
        await GameLogger().logError(
          name,
          'разместить корабль на ${String.fromCharCode(65 + y)}${x + 1}',
          'Поле уже занято кораблем'
        );
        print('Нельзя разместить там! Попробуйте другие координаты.');
      }
    }
    clearConsole();
  }
  
  Future<String> takeTurn(Board opponentBoard) async {
    print('$name, ваш ход:');
    var coords = await inputCoords();
    return await opponentBoard.attack(coords[0], coords[1], name);
  }
  
  Future<void> updateStats(bool won) async {
    if (won) {
      stats.addWin();
    } else {
      stats.addLoss();
    }
    await fileManager.savePlayerStats(stats);
  }
}

class Bot extends Player {
  Bot(int boardSize, FileManager fileManager) : super('Бот', boardSize, fileManager);
  
  @override
  Future<void> placeShips(List<int> shipSizes) async {
    Random rand = Random();
    for (int s in shipSizes) {
      Ship ship = Ship('Корабль размером $s', s);
      while (true) {
        int x = rand.nextInt(board.size);
        int y = rand.nextInt(board.size);
        bool horizontal = rand.nextBool();
        if (await board.placeShip(ship, x, y, horizontal)) break;
      }
    }
  }
  
  @override
  Future<String> takeTurn(Board opponentBoard) async {
    Random rand = Random();
    int x, y;
    do {
      x = rand.nextInt(opponentBoard.size);
      y = rand.nextInt(opponentBoard.size);
    } while (opponentBoard.grid[y][x] == 'X' || opponentBoard.grid[y][x] == 'O');
    
    await Future.delayed(Duration(seconds: 1));
    
    return await opponentBoard.attack(x, y, name);
  }
}

void clearConsole() {
  print('\x1B[2J\x1B[0;0H');
}

List<int> getFleet(int size) {
  if (size <= 5) return [2, 1];
  if (size <= 10) return [4, 3, 3, 2, 2, 2, 1, 1, 1, 1];
  return [5, 4, 4, 3, 3, 3, 2, 2, 2, 2, 1, 1, 1, 1, 1];
}

Map<String, dynamic> collectGameStats(Board board, String playerName) {
  return {
    'player': playerName,
    'hits': board.hits,
    'misses': board.misses,
    'sunkShips': board.sunkShips,
    'damagedShips': board.damagedShips,
    'intactShips': board.intactShips,
    'totalShips': board.ships.length,
  };
}

class GameStream {
  final StreamController<Map<String, dynamic>> _controller = StreamController.broadcast();
  Stream<Map<String, dynamic>> get stream => _controller.stream;
  
  void addMove(String player, String coordinates, String result) {
    _controller.add({
      'player': player,
      'coordinates': coordinates,
      'result': result,
      'timestamp': DateTime.now(),
    });
  }
  
  void dispose() {
    _controller.close();
  }
}

Future<void> main() async {
  final fileManager = FileManager();
  final logger = GameLogger();
  final gameStream = GameStream();
  
  gameStream.stream.listen((move) {
    print('>>> ${move['player']} ходит на ${move['coordinates']} - ${move['result']}');
  });
  
  await Future.delayed(Duration(milliseconds: 100));
  
  print('Добро пожаловать в Морской бой!');
  
  while (true) {
    print('\nВыберите размер поля:');
    print('1. 5x5');
    print('2. 10x10');
    print('3. 15x15');
    stdout.write('Ваш выбор (1-3): ');
    String? input = stdin.readLineSync();
    if (input == null || input.isEmpty) continue;
    
    int choice;
    try {
      choice = int.parse(input);
    } catch (e) {
      print('Неверный ввод!');
      continue;
    }
    
    int boardSize;
    switch (choice) {
      case 1:
        boardSize = 5;
        break;
      case 2:
        boardSize = 10;
        break;
      case 3:
        boardSize = 15;
        break;
      default:
        boardSize = 10;
    }
    
    List<int> fleet = getFleet(boardSize);
    
    print('\nВыберите режим:');
    print('1. Игрок против игрока');
    print('2. Игрок против бота');
    stdout.write('Ваш выбор (1-2): ');
    input = stdin.readLineSync();
    if (input == null || input.isEmpty) continue;
    
    int mode;
    try {
      mode = int.parse(input);
    } catch (e) {
      print('Неверный ввод!');
      continue;
    }
    
    if (mode != 1 && mode != 2) {
      print('Неверный выбор режима!');
      continue;
    }
    
    stdout.write('Имя первого игрока: ');
    String name1 = stdin.readLineSync()!.trim();
    if (name1.isEmpty) name1 = 'Игрок 1';
    
    Player player1 = Player(name1, boardSize, fileManager);
    
    Player player2;
    if (mode == 1) {
      stdout.write('Имя второго игрока: ');
      String name2 = stdin.readLineSync()!.trim();
      if (name2.isEmpty) name2 = 'Игрок 2';
      player2 = Player(name2, boardSize, fileManager);
    } else {
      player2 = Bot(boardSize, fileManager);
    }
    
    await Future.wait([player1._loadStats(), player2._loadStats()]);
    
    final gameData = GameData(player1.name, player2.name);
    
    print('\nСтатистика игроков:');
    print('${player1.stats}');
    print('${player2.stats}');
    
    print('\n${player1.name}, расстановка кораблей...');
    await player1.placeShips(fleet);
    
    print('${player2.name}, расстановка кораблей...');
    await player2.placeShips(fleet);
    
    Player current = player1;
    Board opponentBoard = player2.board;
    
    gameData.player1Stats = collectGameStats(player1.board, player1.name);
    gameData.player2Stats = collectGameStats(player2.board, player2.name);
    await fileManager.saveGameData(gameData);
    
    bool gameFinished = false;
    
    while (!gameFinished) {
      clearConsole();
      print('=' * 50);
      print('ХОДИТ: ${current.name}');
      print('=' * 50);
      
      print('\nВАШЕ ПОЛЕ:');
      current.board.display(showShips: true, showMyShips: true);
      
      print('\nПОЛЕ ПРОТИВНИКА:');
      opponentBoard.display(showShips: false, showMyShips: false);
      
      String result = await current.takeTurn(opponentBoard);
      print('\nРезультат: $result');
      
      gameStream.addMove(current.name, 'последний ход', result);
      
      gameData.moves.add({
        'player': current.name,
        'result': result,
        'timestamp': DateTime.now().toString(),
      });
      gameData.player1Stats = collectGameStats(player1.board, player1.name);
      gameData.player2Stats = collectGameStats(player2.board, player2.name);
      await fileManager.saveGameData(gameData);
      
      if (opponentBoard.allSunk()) {
        print('\n' + '=' * 50);
        print('${current.name} ПОБЕДИЛ!');
        print('=' * 50);
        
        await current.updateStats(true);
        await (current == player1 ? player2 : player1).updateStats(false);
        
        await logger.logAction(
          'Система',
          'окончание игры',
          'Победитель: ${current.name}'
        );
        
        print('\nФИНАЛЬНАЯ СТАТИСТИКА:');
        print('\n${player1.name}:');
        print('  Попаданий: ${player2.board.hits}');
        print('  Промахов: ${player2.board.misses}');
        print('  Потоплено кораблей: ${player2.board.sunkShips}');
        print('  Подбито кораблей: ${player2.board.damagedShips}');
        print('  Целых кораблей: ${player2.board.intactShips}');
        
        print('\n${player2.name}:');
        print('  Попаданий: ${player1.board.hits}');
        print('  Промахов: ${player1.board.misses}');
        print('  Потоплено кораблей: ${player1.board.sunkShips}');
        print('  Подбито кораблей: ${player1.board.damagedShips}');
        print('  Целых кораблей: ${player1.board.intactShips}');
        
        gameFinished = true;
      } else {
        print('\nНажмите Enter для передачи хода...');
        await stdin.readLineSync();
        current = (current == player1) ? player2 : player1;
        opponentBoard = (current == player1) ? player2.board : player1.board;
      }
    }
    
    await fileManager.clearGameData();
    
    await fileManager.clearLogFile();
    
    stdout.write('\nНачать игру заново? (y/n): ');
    String restart = stdin.readLineSync()!.toLowerCase();
    if (restart != 'y') {
      print('Спасибо за игру!');
      break;
    }
    
    clearConsole();
  }
  
  gameStream.dispose();
}