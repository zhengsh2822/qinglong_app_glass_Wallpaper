class EnvBean {
  String? name;
  String? value;
  String? remarks;
  int? status;
  String? sId;
  String? _id;
  int? id;
  int? created;
  String? timestamp;
  String? updatedAt;
  String? createdAt;

  /// 青龙 2.25+：名称命中任务运行控制保留名时为 true，
  /// 该变量不会注入任务环境（旧数据库兜底，列表展示提示用）
  bool? securityBlocked;

  EnvBean({
    this.value,
    this.sId,
    this.created,
    this.status,
    this.timestamp,
    this.name,
    this.remarks,
    this.securityBlocked,
  });

  get nId => _id;

  EnvBean.fromJson(Map<String, dynamic> json) {
    name = json['name'];
    value = json['value'];
    remarks = json['remarks'];
    createdAt = json['createdAt'];
    updatedAt = json['updatedAt'];
    status = json['status'];
    id = json['id'];
    _id = json['_id'];
    sId =
        json.containsKey('_id')
            ? json['_id'].toString()
            : (json.containsKey('id') ? json['id'].toString() : "");
    created = int.tryParse(json['created'].toString());
    timestamp = json['timestamp'];
    securityBlocked =
        json['securityBlocked'] is bool ? json['securityBlocked'] as bool : null;
  }

  Map<String, dynamic> toJson() {
    final Map<String, dynamic> data = <String, dynamic>{};
    data['name'] = name;
    data['value'] = value;
    data['remarks'] = remarks;
    data['status'] = status;
    data['_id'] = _id;
    data['id'] = id;
    data['created'] = created;
    data['timestamp'] = timestamp;
    data['createdAt'] = createdAt;
    data['updatedAt'] = updatedAt;
    if (securityBlocked != null) data['securityBlocked'] = securityBlocked;
    return data;
  }

  // ── 环境变量名称校验（与青龙 2.25 back/shared/taskEnvName.ts 对齐）──

  /// 允许作为任务环境的 QL 客户端连接变量（其余 QL* 均为保留名）
  static const Set<String> _allowedQlNames = <String>{
    'QL_URL',
    'QL_ACCESS_TOKEN',
    'QL_CLIENT_ID',
    'QL_CLIENT_SECRET',
  };

  /// 控制任务运行器或解释器的保留名称（大写）
  static const Set<String> _reservedNames = <String>{
    'TASK_BEFORE',
    'TASK_AFTER',
    'WORK_DIR',
    'TASK_SHELL_PARAMS',
    'SCRIPT_PARAMS',
    'WHICH_PROGRAM',
    'ISJSORPYTHONFILE',
    'EXPORTED_VARIABLES',
    'FOUND_DOUBLE_DASH',
    'LOG_DIR',
    'LOG_PATH',
    'ID',
    'BEGIN_TIMESTAMP',
    'TIME_FORMAT',
    'MTIME_FORMAT',
    'IS_MACOS',
    'RANDOMDELAY',
    'RANDOMDELAYFILEEXTENSIONS',
    'RANDOMDELAYIGNOREDMINUTES',
    'COMMAND_TIMEOUT_TIME',
    'SET_U_ON',
    '_TASK_EXIT_CODE',
    'PATH',
    'HOME',
    'SHELL',
    'ENV',
    'BASH_ENV',
    'BASHOPTS',
    'SHELLOPTS',
    'IFS',
    'CDPATH',
    'GLOBIGNORE',
    'PROMPT_COMMAND',
    'PS4',
    'NODE_OPTIONS',
    'NODE_PATH',
    'PERL5OPT',
    'PERL5DB',
    'PERL5LIB',
    'PERLLIB',
    'PREV_NODE_OPTIONS',
    'PREV_NODE_PATH',
    'PREV_PYTHONPATH',
    'GIT_SSH',
    'GIT_SSH_COMMAND',
    'GIT_ASKPASS',
    'GIT_EXEC_PATH',
    'GIT_TEMPLATE_DIR',
    'SSH_ASKPASS',
  };

  static const List<String> _reservedPrefixes = <String>[
    'BASH_',
    'FILE_',
    'DIR_',
    'LD_',
    'DYLD_',
    'PYTHON',
    'GIT_CONFIG_',
  ];

  /// 名称是否可作为任务环境变量（与后端 isAllowedTaskEnvName 保持一致）。
  /// 不合法时后端写操作返回 400「环境变量名称不可使用」。
  static bool isAllowedTaskEnvName(String? name) {
    if (name == null || !RegExp(r'^[a-zA-Z_][0-9a-zA-Z_]*$').hasMatch(name)) {
      return false;
    }
    final String upper = name.toUpperCase();
    if (_reservedNames.contains(upper)) return false;
    for (final String prefix in _reservedPrefixes) {
      if (upper.startsWith(prefix)) return false;
    }
    if (upper.startsWith('QL') && !_allowedQlNames.contains(upper)) {
      return false;
    }
    return true;
  }

  static EnvBean jsonConversion(Map<String, dynamic> json) {
    return EnvBean.fromJson(json);
  }
}
