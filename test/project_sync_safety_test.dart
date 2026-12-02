import 'package:flutter_test/flutter_test.dart';
import 'package:github_manager/features/projects/data/git_project_upload_service.dart';

void main() {
  test('GitHub Actions workflows are protected from implicit ZIP deletion', () {
    expect(
      GitProjectUploadService.isProtectedRepositoryInfrastructurePath(
        '.github/workflows/android-apk.yml',
      ),
      isTrue,
    );
    expect(
      GitProjectUploadService.isProtectedRepositoryInfrastructurePath(
        r'\.github\workflows\release.yaml',
      ),
      isTrue,
    );
    expect(
      GitProjectUploadService.isProtectedRepositoryInfrastructurePath(
        'lib/main.dart',
      ),
      isFalse,
    );
    expect(
      GitProjectUploadService.isProtectedRepositoryInfrastructurePath(
        '.github/ISSUE_TEMPLATE/bug.md',
      ),
      isFalse,
    );
  });

  test('protected workflows never become stale just because ZIP omitted them', () {
    final zipPaths = <String>{'lib/main.dart'};

    expect(
      GitProjectUploadService.shouldRemoveRepositoryPath(
        path: '.github/workflows/android-apk.yml',
        zipPaths: zipPaths,
      ),
      isFalse,
    );
    expect(
      GitProjectUploadService.shouldRemoveRepositoryPath(
        path: 'lib/old_screen.dart',
        zipPaths: zipPaths,
      ),
      isTrue,
    );
    expect(
      GitProjectUploadService.shouldRemoveRepositoryPath(
        path: 'lib/main.dart',
        zipPaths: zipPaths,
      ),
      isFalse,
    );
  });
  test('workflow obsoleto exige substituto YAML no ZIP e autorização exata', () {
    const old = '.github/workflows/old.yml';
    const newPath = '.github/workflows/new.yaml';
    const zip = {newPath, 'lib/main.dart'};
    expect(GitProjectUploadService.workflowDeletionCandidates(
      [old, newPath, '.github/workflows/README.md'], zip), {old});
    expect(GitProjectUploadService.shouldRemoveRepositoryPath(
      path: old, zipPaths: zip), isFalse);
    expect(GitProjectUploadService.shouldRemoveRepositoryPath(
      path: old, zipPaths: zip, approvedWorkflowDeletions: {old}), isTrue);
    expect(GitProjectUploadService.shouldRemoveRepositoryPath(
      path: newPath, zipPaths: zip, approvedWorkflowDeletions: {newPath}), isFalse);
    expect(GitProjectUploadService.shouldRemoveRepositoryPath(
      path: old, zipPaths: {'lib/main.dart'}, approvedWorkflowDeletions: {old}), isFalse);
    expect(GitProjectUploadService.shouldRemoveRepositoryPath(
      path: old, zipPaths: {'.github/workflows/README.md'}, approvedWorkflowDeletions: {old}), isFalse);
    expect(GitProjectUploadService.shouldRemoveRepositoryPath(
      path: '.github/workflows/README.md', zipPaths: zip,
      approvedWorkflowDeletions: {'.github/workflows/README.md'}), isFalse);
  });
}
