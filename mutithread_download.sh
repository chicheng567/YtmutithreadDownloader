#!/usr/bin/env python3
import os
import subprocess
import time
import sys
from pathlib import Path
import pickle
from datetime import datetime
import threading
from concurrent.futures import ThreadPoolExecutor, as_completed
import random
import re

class ThreadSafeProgressTracker:
    def __init__(self, progress_file="download_progress.pkl"):
        self.progress_file = progress_file
        self.completed_videos = set()
        self.failed_videos = set()
        self.lock = threading.RLock()  # 使用可重入鎖
        self.load_progress()
    
    def load_progress(self):
        with self.lock:
            if os.path.exists(self.progress_file):
                try:
                    with open(self.progress_file, 'rb') as f:
                        data = pickle.load(f)
                        self.completed_videos = data.get('completed', set())
                        self.failed_videos = data.get('failed', set())
                except Exception as e:
                    print(f"Warning: Could not load progress file: {e}")
                    self.completed_videos = set()
                    self.failed_videos = set()
    
    def save_progress(self):
        with self.lock:
            try:
                # 使用臨時文件確保原子性寫入
                temp_file = f"{self.progress_file}.tmp"
                with open(temp_file, 'wb') as f:
                    pickle.dump({
                        'completed': self.completed_videos,
                        'failed': self.failed_videos
                    }, f)
                
                # 原子性替換
                if os.path.exists(self.progress_file):
                    os.remove(self.progress_file)
                os.rename(temp_file, self.progress_file)
            except Exception as e:
                print(f"Warning: Could not save progress: {e}")
    
    def mark_completed(self, video_id):
        with self.lock:
            self.completed_videos.add(video_id)
            # 如果之前失敗過，從失敗集合中移除
            self.failed_videos.discard(video_id)
            self.save_progress()
    
    def mark_failed(self, video_id):
        with self.lock:
            self.failed_videos.add(video_id)
            self.save_progress()
    
    def is_completed(self, video_id):
        with self.lock:
            return video_id in self.completed_videos
    
    def is_failed(self, video_id):
        with self.lock:
            return video_id in self.failed_videos
    
    def get_stats(self):
        with self.lock:
            return len(self.completed_videos), len(self.failed_videos)

class RateLimiter:
    def __init__(self, min_delay=1, max_delay=3):
        self.min_delay = min_delay
        self.max_delay = max_delay
        self.lock = threading.Lock()
        self.last_request_time = {}
    
    def wait(self, thread_id=None):
        if thread_id is None:
            thread_id = threading.current_thread().ident
            
        with self.lock:
            current_time = time.time()
            if thread_id in self.last_request_time:
                time_since_last = current_time - self.last_request_time[thread_id]
                delay = random.uniform(self.min_delay, self.max_delay)
                
                if time_since_last < delay:
                    sleep_time = delay - time_since_last
                    time.sleep(sleep_time)
            
            self.last_request_time[thread_id] = time.time()

def extract_youtube_id(line):
    """Extract YouTube video ID from URL or return if it's already a YouTube ID"""
    line = line.strip()
    
    # Check if it's already a YouTube ID (11 characters, alphanumeric + - and _)
    if re.match(r'^[a-zA-Z0-9_-]{11}$', line):
        return line
    
    # Extract from various YouTube URL formats
    patterns = [
        r'(?:youtube\.com/watch\?v=|youtu\.be/)([a-zA-Z0-9_-]{11})',
        r'youtube\.com/embed/([a-zA-Z0-9_-]{11})',
        r'youtube\.com/v/([a-zA-Z0-9_-]{11})'
    ]
    
    for pattern in patterns:
        match = re.search(pattern, line)
        if match:
            return match.group(1)
    return None

def load_video_data(file_path):
    """Load video data from TXT file (supports YouTube URLs or pure YouTube IDs)"""
    video_tasks = []
    with open(file_path, 'r', encoding='utf-8') as f:
        for line_num, line in enumerate(f, 1):
            line = line.strip()
            if not line or line.startswith('#'):  # Skip empty lines and comments
                continue
                
            youtube_id = extract_youtube_id(line)
            if youtube_id:
                # Use the YouTube ID as both youtube_id and original_video_id
                video_tasks.append((youtube_id, youtube_id))
            else:
                print(f"Warning: Could not extract YouTube ID from line {line_num}: {line}")
    return video_tasks

def create_videos_directory():
    """Create videos directory if it doesn't exist"""
    videos_dir = Path("./videos")
    videos_dir.mkdir(exist_ok=True)
    return videos_dir

def check_cookie_validity(cookies_file):
    """Test if cookies are still valid by trying a simple request"""
    if not cookies_file or not os.path.exists(cookies_file):
        return False
    
    test_cmd = f"""
yt-dlp --cookies "{cookies_file}" \\
--skip-download \\
--quiet \\
--no-warnings \\
"https://www.youtube.com/watch?v=dQw4w9WgXcQ"
"""
    
    try:
        result = subprocess.run(
            ["bash", "-c", test_cmd],
            capture_output=True,
            text=True,
            timeout=30
        )
        return result.returncode == 0
    except:
        return False

def download_video_worker(args):
    """Worker function for downloading a single video"""
    youtube_id, original_id, videos_dir, cookies_file, rate_limiter = args
    
    if not youtube_id:
        return original_id, False, "No YouTube ID"
    
    # 檢查文件是否已存在
    for ext in ['mp4', 'webm', 'mkv']:
        if (videos_dir / f"{original_id}.{ext}").exists():
            return original_id, True, "Already exists"
    
    # 速率限制
    rate_limiter.wait()
    
    output_path = videos_dir / f"{original_id}.%(ext)s"
    cookies_param = f'--cookies "{cookies_file}"' if cookies_file else ""
    
    cmd = f"""
yt-dlp "https://www.youtube.com/watch?v={youtube_id}" \\
-o "{output_path}" \\
--format "best[height<=720]/best" \\
--no-playlist \\
--retries 3 \\
{cookies_param}
"""
    
    try:
        thread_id = threading.current_thread().ident
        print(f"[Thread {thread_id % 10000}] Downloading {original_id} ({youtube_id})...")
        
        result = subprocess.run(
            ["bash", "-c", cmd],
            capture_output=True,
            text=True,
            timeout=600
        )
        
        if result.returncode == 0:
            print(f"[Thread {thread_id % 10000}] ✓ Successfully downloaded {original_id}")
            return original_id, True, "Success"
        else:
            error_msg = result.stderr.lower()
            if "sign in to confirm you're not a bot" in error_msg:
                print(f"[Thread {thread_id % 10000}] ✗ Cookie expired for {original_id}")
                return original_id, "cookie_expired", "Cookie expired"
            elif any(x in error_msg for x in ["private video", "unavailable", "deleted"]):
                print(f"[Thread {thread_id % 10000}] ✗ Video {original_id} unavailable")
                return original_id, False, "Video unavailable"
            else:
                error_short = result.stderr[:100] + "..." if len(result.stderr) > 100 else result.stderr
                print(f"[Thread {thread_id % 10000}] ✗ Failed {original_id}: {error_short}")
                return original_id, False, f"Download failed: {error_short}"
                
    except subprocess.TimeoutExpired:
        print(f"[Thread {threading.current_thread().ident % 10000}] ✗ Timeout {original_id}")
        return original_id, False, "Timeout"
    except Exception as e:
        print(f"[Thread {threading.current_thread().ident % 10000}] ✗ Error {original_id}: {str(e)}")
        return original_id, False, f"Exception: {str(e)}"

def download_batch_multithreaded(input_file, batch_size=50, start_index=0, 
                                cookies_file=None, max_workers=3):
    """Download videos using multiple threads from TXT file"""
    
    videos_dir = create_videos_directory()
    progress = ThreadSafeProgressTracker()
    rate_limiter = RateLimiter(min_delay=0.5, max_delay=2.0)
    
    # Load video data from TXT file
    video_tasks = load_video_data(input_file)
    
    print(f"Loading TXT file: {input_file}")
    
    total_videos = len(video_tasks)
    end_index = min(start_index + batch_size, total_videos)
    
    print(f"=== Multi-threaded Batch Download ===")
    print(f"Total videos: {total_videos}")
    print(f"Processing videos {start_index + 1} to {end_index}")
    print(f"Max workers: {max_workers}")
    
    completed_count, failed_count = progress.get_stats()
    print(f"Already completed: {completed_count}")
    print(f"Previously failed: {failed_count}")
    
    if cookies_file:
        if check_cookie_validity(cookies_file):
            print(f"✓ Cookies are valid: {cookies_file}")
        else:
            print(f"⚠ Warning: Cookies may be invalid: {cookies_file}")
            response = input("Continue anyway? (y/n): ")
            if response.lower() != 'y':
                return
    
    # 準備待處理的任務
    pending_tasks = []
    for i in range(start_index, end_index):
        youtube_id, original_id = video_tasks[i]
        
        if progress.is_completed(original_id):
            print(f"Skipping {original_id} (already completed)")
            continue
        if progress.is_failed(original_id):
            print(f"Skipping {original_id} (previously failed)")
            continue
            
        pending_tasks.append((youtube_id, original_id, videos_dir, cookies_file, rate_limiter))
    
    if not pending_tasks:
        print("No videos to download in this batch!")
        return
    
    print(f"Starting download of {len(pending_tasks)} videos with {max_workers} threads...")
    
    batch_success = 0
    batch_failed = 0
    cookie_expired_count = 0
    
    # 執行多線程下載
    with ThreadPoolExecutor(max_workers=max_workers) as executor:
        # 提交所有任務
        future_to_task = {
            executor.submit(download_video_worker, task): task[1]  # task[1] is original_id
            for task in pending_tasks
        }
        
        # 處理完成的任務
        for future in as_completed(future_to_task):
            original_id = future_to_task[future]
            try:
                video_id, result, message = future.result()
                
                if result is True:
                    progress.mark_completed(video_id)
                    batch_success += 1
                elif result == "cookie_expired":
                    cookie_expired_count += 1
                    print(f"\n🚨 Cookie expired detected! Stopping batch.")
                    break
                else:
                    progress.mark_failed(video_id)
                    batch_failed += 1
                    
            except Exception as e:
                print(f"Task for {original_id} generated an exception: {e}")
                progress.mark_failed(original_id)
                batch_failed += 1
    
    print(f"\n=== Batch Complete ===")
    print(f"Batch success: {batch_success}")
    print(f"Batch failed: {batch_failed}")
    print(f"Cookie expired: {cookie_expired_count}")
    
    completed_count, failed_count = progress.get_stats()
    print(f"Total completed: {completed_count}")
    
    if cookie_expired_count > 0:
        print(f"\n🚨 Cookie expired during batch processing!")
        print(f"Please update your cookies and restart")
        print(f"Command: python {sys.argv[0]} {input_file} --batch-size {batch_size} --start {start_index} --cookies NEW_COOKIES_FILE")
    elif end_index < total_videos:
        print(f"\nNext batch command:")
        print(f"python {sys.argv[0]} {input_file} --batch-size {batch_size} --start {end_index} --workers {max_workers} --cookies {cookies_file or 'COOKIES_FILE'}")

def main():
    import argparse
    
    parser = argparse.ArgumentParser(description="Multi-threaded YouTube downloader with batch processing")
    parser.add_argument("input_file", help="TXT file containing YouTube URLs (https://www.youtube.com/watch?v=ID) or pure YouTube IDs (one per line)")
    parser.add_argument("--batch-size", "-b", type=int, default=50, 
                       help="Number of videos per batch (default: 50)")
    parser.add_argument("--start", "-s", type=int, default=0, 
                       help="Start index (for resuming, default: 0)")
    parser.add_argument("--workers", "-w", type=int, default=3,
                       help="Number of concurrent download threads (default: 3)")
    parser.add_argument("--cookies", "-c", type=str, 
                       help="Path to cookies file")
    parser.add_argument("--check-cookies", action="store_true",
                       help="Only check if cookies are valid")
    parser.add_argument("--reset-progress", action="store_true",
                       help="Reset download progress")
    
    args = parser.parse_args()
    
    if not os.path.exists(args.input_file):
        print(f"Error: {args.input_file} not found")
        sys.exit(1)
        
    # Validate file format (only TXT supported)
    file_ext = Path(args.input_file).suffix.lower()
    if file_ext != '.txt':
        print(f"Error: Unsupported file format '{file_ext}'. Only .txt format is supported.")
        sys.exit(1)
    
    if args.reset_progress:
        if os.path.exists("download_progress.pkl"):
            os.remove("download_progress.pkl")
            print("Progress reset")
        return
    
    if args.check_cookies:
        if not args.cookies:
            print("Please specify cookies file with --cookies")
            sys.exit(1)
        if check_cookie_validity(args.cookies):
            print("✓ Cookies are valid")
        else:
            print("✗ Cookies are invalid or expired")
        return
    
    # 限制最大線程數以避免過多併發
    max_workers = min(args.workers, 8)
    if args.workers != max_workers:
        print(f"Warning: Limited workers to {max_workers} (requested: {args.workers})")
    
    download_batch_multithreaded(args.input_file, args.batch_size, args.start, 
                                args.cookies, max_workers)

if __name__ == "__main__":
    main()