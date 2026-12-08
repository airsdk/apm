/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		8/12/2026
 */
package com.apm.client.commands.project.processes
{
	import com.apm.client.APM;
	import com.apm.client.Consts;
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessBase;
	import com.apm.data.project.CreateProjectData;

	import flash.events.ErrorEvent;
	import flash.events.Event;
	import flash.events.HTTPStatusEvent;
	import flash.events.IOErrorEvent;
	import flash.events.SecurityErrorEvent;
	import flash.net.URLLoader;
	import flash.net.URLRequest;
	import flash.net.URLRequestHeader;
	import flash.net.URLRequestMethod;


	/**
	 * Resolves the latest GitHub Release tag when no explicit ref/tag was specified
	 * (or when "latest" was requested). Falls back to the repository's default branch
	 * if the repository has no published releases.
	 */
	public class InitCreateResolveGitHubRefProcess extends ProcessBase
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "InitCreateResolveGitHubRefProcess";


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _data:CreateProjectData;
		private var _loader:URLLoader;
		private var _httpStatus:int = 0;


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		public function InitCreateResolveGitHubRefProcess( data:CreateProjectData )
		{
			super();
			_data = data;
		}


		override public function start( completeCallback:Function = null, failureCallback:Function = null ):void
		{
			super.start( completeCallback, failureCallback );

			// If an explicit tag/branch/SHA was provided, use it directly
			if (_data.githubRef != null && _data.githubRef.length > 0 && _data.githubRef != "latest")
			{
				Log.d( TAG, "Using explicit GitHub ref: " + _data.githubRef );
				complete();
				return;
			}

			var url:String = "https://api.github.com/repos/" + _data.githubOwner + "/" + _data.githubRepo + "/releases/latest";
			Log.d( TAG, "Resolving latest release: " + url );
			APM.io.showSpinner( "Checking latest release for " + _data.githubOwner + "/" + _data.githubRepo );

			var headers:Array = [];
			headers.push( new URLRequestHeader( "User-Agent", "apm v" + Consts.VERSION ) );
			headers.push( new URLRequestHeader( "Accept", "application/vnd.github+json" ) );

			var githubToken:String = APM.config.user.githubToken;
			if (githubToken != null && githubToken.length > 0)
			{
				headers.push( new URLRequestHeader( "Authorization", "token " + githubToken ) );
			}

			var req:URLRequest = new URLRequest( url );
			req.method = URLRequestMethod.GET;
			req.requestHeaders = headers;

			_loader = new URLLoader();
			_loader.addEventListener( Event.COMPLETE, loader_completeHandler );
			_loader.addEventListener( HTTPStatusEvent.HTTP_STATUS, loader_statusHandler );
			_loader.addEventListener( IOErrorEvent.IO_ERROR, loader_errorHandler );
			_loader.addEventListener( SecurityErrorEvent.SECURITY_ERROR, loader_errorHandler );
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
				_loader.removeEventListener( HTTPStatusEvent.HTTP_STATUS, loader_statusHandler );
				_loader.removeEventListener( IOErrorEvent.IO_ERROR, loader_errorHandler );
				_loader.removeEventListener( SecurityErrorEvent.SECURITY_ERROR, loader_errorHandler );
				_loader = null;
			}
		}


		private function loader_statusHandler( event:HTTPStatusEvent ):void
		{
			_httpStatus = event.status;
			Log.d( TAG, "loader_statusHandler(): " + _httpStatus );
		}


		private function loader_completeHandler( event:Event ):void
		{
			var raw:String = String( _loader.data );
			cleanupLoader();

			try
			{
				var release:Object = JSON.parse( raw );
				if (release != null && release.hasOwnProperty( "tag_name" ) && String( release.tag_name ).length > 0)
				{
					_data.githubRef = String( release.tag_name );
					_data.sourceDescription = "github:" + _data.githubOwner + "/" + _data.githubRepo + "#" + _data.githubRef;
					APM.io.stopSpinner( true, "Found latest release: " + _data.githubRef );
					complete();
					return;
				}
			}
			catch (e:Error)
			{
				Log.e( TAG, e );
			}

			APM.io.stopSpinner( false, "Invalid release response" );
			failure( "Failed to parse latest release metadata for GitHub repository '" + _data.sourceDescription + "'" );
		}


		private function loader_errorHandler( event:Event ):void
		{
			cleanupLoader();
			if (_httpStatus == 404)
			{
				Log.d( TAG, "No published latest release (HTTP 404); falling back to default branch" );
				fallbackToDefaultBranch();
				return;
			}

			if (_httpStatus == 401 || _httpStatus == 403 || _httpStatus == 429)
			{
				var authErr:String = "[" + _httpStatus + "] Access denied or rate limited for GitHub repository '" + _data.sourceDescription
						+ "'. Check your github access token or API rate limit.";
				APM.io.stopSpinner( false, "Access denied" );
				failure( authErr );
				return;
			}

			var detail:String = (event is ErrorEvent) ? ErrorEvent( event ).text : "";
			var statusPrefix:String = (_httpStatus > 0) ? "[" + _httpStatus + "] " : "";
			var errMsg:String = statusPrefix + "Failed to check latest release for GitHub repository '" + _data.sourceDescription + "'"
					+ ((detail.length > 0) ? ": " + detail : "");
			APM.io.stopSpinner( false, "Failed to resolve release" );
			failure( errMsg );
		}


		private function fallbackToDefaultBranch():void
		{
			_data.githubRef = null;
			_data.sourceDescription = "github:" + _data.githubOwner + "/" + _data.githubRepo;
			APM.io.stopSpinner( true, "", true );
			complete();
		}

	}
}
