import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

void main() {
  runApp(const GitMarkdownApp());
}

class GitMarkdownApp extends StatelessWidget {
  const GitMarkdownApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'MD发布工具',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: const MarkdownEditorPage(),
    );
  }
}

class AppSecrets {
  const AppSecrets({
    required this.lskyApiUrl,
    required this.lskyToken,
    required this.githubContentsApiUrl,
    required this.githubToken,
  });

  final String lskyApiUrl;
  final String lskyToken;
  final String githubContentsApiUrl;
  final String githubToken;

  factory AppSecrets.fromJson(Map<String, dynamic> json) {
    final String lskyApiUrl = (json['lskyApiUrl'] as String? ?? '').trim();
    final String lskyToken = (json['lskyToken'] as String? ?? '').trim();
    final String githubContentsApiUrl =
        (json['githubContentsApiUrl'] as String? ?? '').trim();
    final String githubToken = (json['githubToken'] as String? ?? '').trim();

    if (lskyApiUrl.isEmpty) {
      throw const FormatException('assets/secrets.json 缺少 lskyApiUrl');
    }

    if (lskyToken.isEmpty) {
      throw const FormatException('assets/secrets.json 缺少 lskyToken');
    }

    if (githubContentsApiUrl.isEmpty) {
      throw const FormatException('assets/secrets.json 缺少 githubContentsApiUrl');
    }

    if (githubToken.isEmpty) {
      throw const FormatException('assets/secrets.json 缺少 githubToken');
    }

    return AppSecrets(
      lskyApiUrl: lskyApiUrl,
      lskyToken: lskyToken,
      githubContentsApiUrl: githubContentsApiUrl,
      githubToken: githubToken,
    );
  }
}

class MarkdownEditorPage extends StatefulWidget {
  const MarkdownEditorPage({super.key});

  @override
  State<MarkdownEditorPage> createState() => _MarkdownEditorPageState();
}

class _MarkdownEditorPageState extends State<MarkdownEditorPage> {
  // 本地敏感配置文件。真实文件被 .gitignore 忽略，不提交到仓库。
  static const String _secretsAssetPath = 'assets/secrets.json';
  static const Duration _uploadTimeout = Duration(seconds: 30);

  final Dio _dio = Dio();
  final ImagePicker _imagePicker = ImagePicker();
  final TextEditingController _titleController = TextEditingController();
  final TextEditingController _contentController = TextEditingController();

  AppSecrets? _secrets;
  String? _secretsError;
  bool _isPickingImage = false;
  bool _isUploadingImage = false;
  bool _isPublishing = false;

  @override
  void initState() {
    super.initState();
    _loadSecrets();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _loadSecrets() async {
    try {
      final String rawText = await rootBundle.loadString(_secretsAssetPath);
      final dynamic jsonObject = jsonDecode(rawText);

      if (jsonObject is! Map<String, dynamic>) {
        throw const FormatException('assets/secrets.json 必须是 JSON 对象');
      }

      final AppSecrets secrets = AppSecrets.fromJson(jsonObject);
      if (!mounted) {
        return;
      }

      setState(() {
        _secrets = secrets;
        _secretsError = null;
      });

      print('本地敏感配置读取成功');
    } catch (error) {
      final String message = '读取本地敏感配置失败，请检查 $_secretsAssetPath: $error';
      print(message);

      if (!mounted) {
        return;
      }

      setState(() {
        _secrets = null;
        _secretsError = message;
      });
    }
  }

  AppSecrets? _requireSecrets() {
    final AppSecrets? secrets = _secrets;
    if (secrets != null) {
      return secrets;
    }

    final String message = _secretsError ?? '本地敏感配置尚未加载完成';
    print(message);
    _showErrorMessage('缺少本地 Token 配置，请查看控制台日志');
    return null;
  }

  Future<void> _pickAndUploadImage() async {
    final AppSecrets? secrets = _requireSecrets();
    if (secrets == null || _isPickingImage || _isUploadingImage) {
      return;
    }

    XFile? pickedImage;
    setState(() {
      _isPickingImage = true;
    });

    try {
      // 1. 调用 Android 系统相册选择一张图片。此阶段只是选图，不显示“上传中”。
      pickedImage = await _imagePicker.pickImage(
        source: ImageSource.gallery,
      );
    } catch (error) {
      print('打开系统相册失败: $error');
      _showErrorMessage('打开系统相册失败，请查看控制台日志');
      return;
    } finally {
      if (mounted) {
        setState(() {
          _isPickingImage = false;
        });
      }
    }

    if (pickedImage == null) {
      print('用户取消了图片选择');
      return;
    }

    setState(() {
      _isUploadingImage = true;
    });

    try {
      // 2. Lsky Pro 要求 multipart/form-data，文件字段名必须是 file。
      final MultipartFile imageFile = await MultipartFile.fromFile(
        pickedImage.path,
        filename: pickedImage.name,
      );
      final FormData formData = FormData.fromMap(<String, dynamic>{
        'file': imageFile,
      });

      final Response<dynamic> response = await _dio.post<dynamic>(
        secrets.lskyApiUrl,
        data: formData,
        options: Options(
          sendTimeout: _uploadTimeout,
          receiveTimeout: _uploadTimeout,
          headers: <String, String>{
            'Authorization': _buildBearerAuthorization(secrets.lskyToken),
            'Accept': 'application/json',
          },
        ),
      );

      // 3. Lsky Pro 成功响应必须是 status=true，并从 data.links.url 取 HTTPS 链接。
      final String imageUrl = _extractLskyImageUrl(response.data);
      final String imageName = _buildImageName(pickedImage);
      final String markdownImage = '![$imageName]($imageUrl)';

      _appendMarkdownImageToEnd(markdownImage);
      _showMessage('图片已插入正文');
      print('图片上传成功: $imageUrl');
    } on DioException catch (error) {
      print('图片上传失败 DioException: ${error.message}');
      print('图片上传响应: ${error.response?.data}');
      _showErrorMessage(_buildUploadErrorMessage(error));
    } on FormatException catch (error) {
      print('图片上传响应格式错误: ${error.message}');
      _showErrorMessage(error.message);
    } catch (error) {
      print('图片上传发生未知错误: $error');
      _showErrorMessage('图片上传失败，请查看控制台日志');
    } finally {
      if (mounted) {
        setState(() {
          _isUploadingImage = false;
        });
      }
    }
  }

  String _buildBearerAuthorization(String token) {
    final String trimmedToken = token.trim();
    if (trimmedToken.toLowerCase().startsWith('bearer ')) {
      return trimmedToken;
    }

    return 'Bearer $trimmedToken';
  }

  String _extractLskyImageUrl(dynamic responseData) {
    if (responseData is! Map) {
      throw const FormatException('图床返回格式错误：响应不是 JSON 对象');
    }

    if (responseData['status'] != true) {
      final String message = responseData['message']?.toString() ?? '图床返回上传失败';
      throw FormatException(message);
    }

    final dynamic data = responseData['data'];
    final dynamic links = data is Map ? data['links'] : null;
    final dynamic url = links is Map ? links['url'] : null;

    if (url is String && url.trim().startsWith('https://')) {
      return url.trim();
    }

    throw const FormatException('图床上传成功，但未找到 data.links.url 图片链接');
  }

  String _buildImageName(XFile image) {
    final String imageName = image.name.trim();
    if (imageName.isNotEmpty) {
      final int extensionIndex = imageName.lastIndexOf('.');
      if (extensionIndex > 0) {
        return imageName.substring(0, extensionIndex);
      }

      return imageName;
    }

    return 'image-${DateTime.now().millisecondsSinceEpoch}';
  }

  void _appendMarkdownImageToEnd(String markdownImage) {
    final String oldText = _contentController.text;
    final String newText = '$oldText\n$markdownImage';

    _contentController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newText.length),
    );
  }

  String _buildUploadErrorMessage(DioException error) {
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return '图片上传超时，请检查网络后重试';
    }

    if (error.response?.statusCode == 401 || error.response?.statusCode == 403) {
      return '图片上传鉴权失败，请检查兰空图床 Token';
    }

    final dynamic responseData = error.response?.data;
    if (responseData is Map && responseData['message'] != null) {
      return '图片上传失败：${responseData['message']}';
    }

    return '图片上传失败，请查看控制台日志';
  }

  String _buildGithubPublishErrorMessage(DioException error) {
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return '发布到 GitHub 超时，请检查网络后重试';
    }

    if (error.response?.statusCode == 401 || error.response?.statusCode == 403) {
      return '发布到 GitHub 鉴权失败，请检查 GitHub Token 权限';
    }

    final dynamic responseData = error.response?.data;
    if (responseData is Map && responseData['message'] != null) {
      return '发布到 GitHub 失败：${responseData['message']}';
    }

    return '发布失败，请查看控制台日志';
  }

  Future<void> _publishToGithub() async {
    final AppSecrets? secrets = _requireSecrets();
    if (secrets == null || _isPublishing) {
      return;
    }

    final String title = _titleController.text.trim();
    final String content = _contentController.text;

    if (title.isEmpty) {
      _showMessage('请先输入文章标题');
      return;
    }

    if (content.trim().isEmpty) {
      _showMessage('请先输入 Markdown 正文');
      return;
    }

    setState(() {
      _isPublishing = true;
    });

    String dialogTitle = '发布失败';
    String dialogMessage = '发布失败，请查看控制台日志';
    bool publishSucceeded = false;

    try {
      final String fileName = _buildMarkdownFileName(title);
      final String encodedPath = Uri.encodeComponent(fileName);
      final String githubContentsApiUrl = secrets.githubContentsApiUrl
          .replaceFirst(RegExp(r'/$'), '');
      final String url = '$githubContentsApiUrl/$encodedPath';

      // GitHub Contents API 要求文件内容必须是 Base64 编码。
      final String base64Content = base64Encode(utf8.encode(content));
      final Map<String, dynamic> requestBody = <String, dynamic>{
        'message': 'Publish $fileName',
        'content': base64Content,
      };

      // 如果仓库里已经存在同名文件，GitHub PUT 更新时必须携带 sha。
      final String? existingSha = await _fetchGithubFileSha(url, secrets);
      if (existingSha != null) {
        requestBody['sha'] = existingSha;
      }

      final Response<dynamic> response = await _dio.put<dynamic>(
        url,
        data: requestBody,
        options: Options(
          headers: <String, String>{
            'Authorization': 'token ${secrets.githubToken}',
            'Accept': 'application/vnd.github+json',
          },
        ),
      );

      print('发布到 GitHub 成功: ${response.data}');
      publishSucceeded = true;
      dialogTitle = '发布成功';
      dialogMessage = '文章已发布到 GitHub：$fileName';
    } on DioException catch (error) {
      print('发布到 GitHub 失败 DioException: ${error.message}');
      print('发布到 GitHub 响应: ${error.response?.data}');
      dialogMessage = _buildGithubPublishErrorMessage(error);
    } catch (error) {
      print('发布到 GitHub 发生未知错误: $error');
      dialogMessage = '发布失败，请查看控制台日志';
    } finally {
      if (mounted) {
        setState(() {
          _isPublishing = false;
        });
      }
    }

    await _showGithubPublishDialog(
      title: dialogTitle,
      message: dialogMessage,
      isSuccess: publishSucceeded,
    );
  }

  Future<String?> _fetchGithubFileSha(String url, AppSecrets secrets) async {
    try {
      final Response<dynamic> response = await _dio.get<dynamic>(
        url,
        options: Options(
          headers: <String, String>{
            'Authorization': 'token ${secrets.githubToken}',
            'Accept': 'application/vnd.github+json',
          },
        ),
      );

      final dynamic data = response.data;
      if (data is Map && data['sha'] is String) {
        return data['sha'] as String;
      }
    } on DioException catch (error) {
      if (error.response?.statusCode == 404) {
        // 404 表示文件不存在，后续 PUT 会走新建文件流程。
        return null;
      }

      print('查询 GitHub 文件 sha 失败 DioException: ${error.message}');
      print('查询 GitHub 文件 sha 响应: ${error.response?.data}');
      rethrow;
    } catch (error) {
      print('查询 GitHub 文件 sha 发生未知错误: $error');
      rethrow;
    }

    return null;
  }

  String _buildMarkdownFileName(String title) {
    // 过滤掉 Windows / Android / GitHub 路径中不适合作为文件名的字符。
    final String safeTitle = title
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return '$safeTitle.md';
  }

  Future<void> _showGithubPublishDialog({
    required String title,
    required String message,
    required bool isSuccess,
  }) async {
    if (!mounted) {
      return;
    }

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext dialogContext) {
        final Color iconColor = isSuccess
            ? Theme.of(dialogContext).colorScheme.primary
            : Theme.of(dialogContext).colorScheme.error;

        return AlertDialog(
          title: Row(
            children: <Widget>[
              Icon(
                isSuccess ? Icons.check_circle_outline : Icons.error_outline,
                color: iconColor,
              ),
              const SizedBox(width: 8),
              Text(title),
            ],
          ),
          content: Text(message),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('确定'),
            ),
          ],
        );
      },
    );
  }

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  void _showErrorMessage(String message) {
    if (!mounted) {
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Theme.of(context).colorScheme.error,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool hasSecrets = _secrets != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('MD发布工具'),
        actions: <Widget>[
          IconButton(
            tooltip: _isUploadingImage ? '图片上传中' : '插入图片',
            onPressed: hasSecrets && !_isPickingImage && !_isUploadingImage
                ? _pickAndUploadImage
                : null,
            icon: _isUploadingImage
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.image_outlined),
          ),
          IconButton(
            tooltip: '发布到 GitHub',
            onPressed: hasSecrets && !_isPublishing ? _publishToGithub : null,
            icon: _isPublishing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.cloud_upload_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 6, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_secretsError != null) ...<Widget>[
                Text(
                  'Token 配置读取失败，请检查 assets/secrets.json',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: _titleController,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: '文章标题',
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: TextField(
                  controller: _contentController,
                  expands: true,
                  maxLines: null,
                  minLines: null,
                  keyboardType: TextInputType.multiline,
                  textAlignVertical: TextAlignVertical.top,
                  decoration: const InputDecoration(
                    labelText: 'Markdown 正文',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 10,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}







