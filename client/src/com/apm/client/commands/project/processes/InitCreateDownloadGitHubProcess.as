/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		7/12/2026
 */
package com.apm.client.commands.project.processes
{
	import com.apm.client.APM;
	import com.apm.client.Consts;
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessBase;
	import com.apm.data.project.CreateProjectData;
	import com.apm.utils.FileUtils;

	import flash.events.Event;
	import flash.events.HTTPStatusEvent;
	import flash.events.IOErrorEvent;
	import flash.events.ProgressEvent;
	import flash.events.SecurityErrorEvent;
	import flash.filesystem.File;
	import flash.filesystem.FileMode;
	import flash.filesystem.FileStream;
	import flash.net.URLLoader;
	import flash.net.URLLoaderDataFormat;
	import flash.net.URLRequest;
	import flash.net.URLRequestHeader;
	import flash.net.URLRequestMethod;
	import flash.utils.ByteArray;


	/**
	 * Downloads a GitHub repository zipball into a temporary archive file.
	 * Uses the user's configured githubToken when present so private repositories are supported.
	 */
	public class InitCreateDownloadGitHubProcess extends ProcessBase
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "InitCreateDownloadGitHubProcess";


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _data:CreateProjectData;
		private var _loader:URLLoader;
		private var _httpStatus:int = 0;
		private var _downloadedFile:File;


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		public function InitCreateDownloadGitHubProcess( data:CreateProjectData )
		{
			super();
			_data = data;
		}


		override public function start( completeCallback:Function = null, failureCallback:Function = null ):void
		{
			super.start( completeCallback, failureCallback );

			var tmpDir:File = FileUtils.tmpDirectory;
			if (!tmpDir.exists) tmpDir.createDirectory();
			_downloadedFile = tmpDir.resolvePath(
					"github-" + _data.githubOwner + "-" + _data.githubRepo + "-" + new Date().time + ".zip"
			);

			var url:String = "https://api.github.com/repos/" + _data.githubOwner + "/" + _data.githubRepo + "/zipball";
			if (_data.githubRef != null && _data.githubRef.length > 0)
			{
				var encodedSegments:Array = [];
				for each (var seg:String in _data.githubRef.split( "/" ))
				{
					encodedSegments.push( encodeURIComponent( seg ) );
				}
				url += "/" + encodedSegments.join( "/" );
			}

			Log.d( TAG, "start(): " + url );
			APM.io.showProgressBar( "Downloading template : " + _data.sourceDescription );

			var headers:Array = [];
			headers.push( new URLRequestHeader( "User-Agent", "apm v" + Consts.VERSION ) );
			headers.push( new URLRequestHeader( "Accept", "application/vnd.github+json" ) );

			var githubToken:String = APM.config.user.githubToken;
			if (githubToken != null && githubToken.length > 0)
			{
				Log.d( TAG, "Attaching github auth token." );
				headers.push( new URLRequestHeader( "Authorization", "token " + githubToken ) );
			}

			var req:URLRequest = new URLRequest( url );
			req.method = URLRequestMethod.GET;
			req.requestHeaders = headers;

			_loader = new URLLoader();
			_loader.dataFormat = URLLoaderDataFormat.BINARY;
			_loader.addEventListener( Event.COMPLETE, loader_completeHandler );
			_loader.addEventListener( ProgressEvent.PROGRESS, loader_progressHandler );
			_loader.addEventListener( IOErrorEvent.IO_ERROR, loader_errorHandler );
			_loader.addEventListener( HTTPStatusEvent.HTTP_STATUS, loader_statusHandler );
			_loader.addEventListener( SecurityErrorEvent.SECURITY_ERROR, loader_securityErrorHandler );
			_loader.load( req );
		}


		////////////////////////////////////////////////////////
		//  INTERNALS
		//

		private function cleanupLoader():void
		{
			if (_loader != null)
			{
				_loader.removeEventListener( Event.COMPLETE, loader_completeHandler );
				_loader.removeEventListener( ProgressEvent.PROGRESS, loader_progressHandler );
				_loader.removeEventListener( IOErrorEvent.IO_ERROR, loader_errorHandler );
				_loader.removeEventListener( HTTPStatusEvent.HTTP_STATUS, loader_statusHandler );
				_loader.removeEventListener( SecurityErrorEvent.SECURITY_ERROR, loader_securityErrorHandler );
				_loader = null;
			}
		}


		private function loader_progressHandler( event:ProgressEvent ):void
		{
			if (event.bytesTotal > 0)
			{
				APM.io.updateProgressBar(
						event.bytesLoaded / event.bytesTotal,
						"Downloading template : " + _data.sourceDescription );
			}
		}


		private function loader_completeHandler( event:Event ):void
		{
			var data:ByteArray = _loader.data as ByteArray;
			cleanupLoader();

			var saveError:Error = null;
			var fileStream:FileStream = new FileStream();
			try
			{
				fileStream.open( _downloadedFile, FileMode.WRITE );
				fileStream.writeBytes( data, 0, data.length );
			}
			catch (e:Error)
			{
				saveError = e;
			}
			finally
			{
				fileStream.close();
			}

			if (saveError != null)
			{
				Log.e( TAG, saveError );
				APM.io.completeProgressBar( false, saveError.message );
				failure( "Failed to save downloaded GitHub archive: " + saveError.message );
				return;
			}

			_data.archiveFile = _downloadedFile;
			APM.io.completeProgressBar( true, "downloaded" );
			complete();
		}


		private function loader_statusHandler( event:HTTPStatusEvent ):void
		{
			Log.d( TAG, "loader_statusHandler(): " + event.status );
			_httpStatus = event.status;
		}


		private function loader_errorHandler( event:IOErrorEvent ):void
		{
			cleanupLoader();
			var message:String;
			switch (_httpStatus)
			{
				case 404:
					message = "[404] Could not access GitHub repository '" + _data.sourceDescription
							+ "'. Check the repository name/ref, or set your github access token if it is private.";
					break;
				case 401:
				case 403:
				case 429:
					message = "[" + _httpStatus + "] Access denied or rate limited for GitHub repository '" + _data.sourceDescription
							+ "'. Check your github access token or API rate limit.";
					break;
				default:
					message = "Failed to download GitHub repository '" + _data.sourceDescription + "': " + event.text;
			}
			APM.io.completeProgressBar( false, "failed" );
			failure( message );
		}


		private function loader_securityErrorHandler( event:SecurityErrorEvent ):void
		{
			cleanupLoader();
			APM.io.completeProgressBar( false, "failed" );
			failure( "Security error downloading GitHub repository: " + event.text );
		}

	}
}
