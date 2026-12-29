"""Unit tests for restarting the backup scheduler thread.

A restore deletes the scheduler's lock file while its thread is asleep. A
status request in that window used to stop the thread without starting another.
"""

import threading
import time

import pytest

import backup_scheduler
from backup_scheduler import BackupScheduler


@pytest.fixture
def scheduler(tmp_path, monkeypatch):
    """A scheduler with its own lock and backup folder, and no database."""
    monkeypatch.setenv("HOSTNAME", "test-container")
    monkeypatch.setattr(backup_scheduler, "create_notification", lambda **_kwargs: None)
    monkeypatch.setattr(BackupScheduler, "_get_settings", lambda _self: {"backup_enabled": False})
    monkeypatch.setattr(BackupScheduler, "_validate_settings", lambda _self, _settings: None)

    instance = BackupScheduler()
    instance.lock_file = tmp_path / "backup.lock"
    instance.backup_dir = tmp_path / "backups"
    instance.backup_dir.mkdir()
    # Called once the loop has done its checks and is about to sleep.
    instance.checked = threading.Event()
    monkeypatch.setattr(instance, "_should_run_backup", lambda _settings: instance.checked.set())

    yield instance

    instance.stop()


def test_retry_keeps_a_live_thread_when_the_lock_file_is_gone(scheduler):
    scheduler.start()
    assert scheduler.checked.wait(3)
    thread = scheduler.thread
    scheduler.lock_file.unlink()

    assert scheduler.retry_start_if_permission_fixed() is False

    assert scheduler.running is True
    assert scheduler.thread is thread
    assert thread.is_alive()
    assert scheduler.lock_file.exists()  # so the status shows it as running


def test_retry_starts_a_scheduler_that_is_not_running(scheduler):
    assert scheduler.retry_start_if_permission_fixed() is True

    assert scheduler.running is True
    assert scheduler.thread.is_alive()
    assert scheduler.lock_file.exists()


def test_stop_wakes_a_sleeping_thread_so_it_can_start_again(scheduler):
    scheduler.start()
    assert scheduler.checked.wait(3)
    first = scheduler.thread

    started = time.monotonic()
    scheduler.stop()
    assert time.monotonic() - started < 2
    assert not first.is_alive()

    scheduler.checked.clear()
    scheduler.start()
    assert scheduler.checked.wait(3)
    assert scheduler.thread is not first
    assert scheduler.thread.is_alive()
