/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		29/4/2026
 */
package com.apm.client.commands.project.processes
{
	import com.apm.client.APM;
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessBase;

	import flash.desktop.NativeProcess;
	import flash.desktop.NativeProcessStartupInfo;
	import flash.events.IOErrorEvent;
	import flash.events.NativeProcessExitEvent;
	import flash.events.ProgressEvent;
	import flash.filesystem.File;


	/**
	 * Runs a single shell command string inside a given working directory.
	 *
	 * The command is executed via the platform shell:
	 *   macOS / Linux: /bin/sh -c &lt;command&gt;
	 *   Windows:       cmd.exe /c &lt;command&gt;
	 *
	 * Security: the working directory is validated to ensure it is at or below
	 * the declared template root, preventing path traversal by a malicious package.
	 *
	 * A non-zero exit code causes this process to call failure(), halting the queue.
	 */
	public class RunTemplateScriptProcess extends ProcessBase
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "RunTemplateScriptProcess";


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _command:String;
		private var _workingDir:File;
		private var _templateRoot:File;
		private var _label:String;
		private var _process:NativeProcess;
		private var _stdErr:String = "";


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		/**
		 * @param command       Shell command string to execute
		 * @param workingDir    Directory in which to run the command
		 * @param templateRoot  Root of the extracted template; used to validate workingDir
		 * @param label         Short human-readable label shown in output (e.g. "init", "compile")
		 */
		public function RunTemplateScriptProcess(
				command:String,
				workingDir:File,
				templateRoot:File,
				label:String = "script" )
		{
			super();
			_command = command;
			_workingDir = workingDir;
			_templateRoot = templateRoot;
			_label = label;
		}


		override public function start( completeCallback:Function = null, failureCallback:Function = null ):void
		{
			super.start( completeCallback, failureCallback );

			// Validate that the working directory stays within the template root
			if (!isWithinTemplateRoot( _workingDir, _templateRoot ))
			{
				var msg:String = "Script working directory '" + _workingDir.nativePath
						+ "' is outside the template root; refusing to execute.";
				APM.io.writeError( TAG, msg );
				failure( msg );
				return;
			}

			if (!NativeProcess.isSupported)
			{
				var unsupportedMsg:String = "NativeProcess is not supported; cannot run template script.";
				APM.io.writeError( TAG, unsupportedMsg );
				failure( unsupportedMsg );
				return;
			}

			APM.io.writeLine( "Running " + _label + " script ..." );
			Log.d( TAG, "start(): " + _label + " :: " + _command );

			var processArgs:Vector.<String> = new Vector.<String>();
			var executable:File;

			if (APM.config.isWindows)
			{
				executable = new File( "C:\\Windows\\System32\\cmd.exe" );
				processArgs.push( "/c" );
				processArgs.push( _command );
			}
			else
			{
				// macOS and Linux
				executable = new File( "/bin/sh" );
				processArgs.push( "-c" );
				processArgs.push( _command );
			}

			if (!executable.exists)
			{
				var noShellMsg:String = "Shell executable not found at " + executable.nativePath;
				APM.io.writeError( TAG, noShellMsg );
				failure( noShellMsg );
				return;
			}

			var processStartupInfo:NativeProcessStartupInfo = new NativeProcessStartupInfo();
			processStartupInfo.executable = executable;
			processStartupInfo.arguments = processArgs;
			processStartupInfo.workingDirectory = _workingDir;

			_process = new NativeProcess();
			_process.addEventListener( NativeProcessExitEvent.EXIT, onExit );
			_process.addEventListener( ProgressEvent.STANDARD_OUTPUT_DATA, onOutputData );
			_process.addEventListener( ProgressEvent.STANDARD_ERROR_DATA, onErrorData );
			_process.addEventListener( IOErrorEvent.STANDARD_OUTPUT_IO_ERROR, onIOError );
			_process.addEventListener( IOErrorEvent.STANDARD_ERROR_IO_ERROR, onIOError );

			_process.start( processStartupInfo );
		}


		////////////////////////////////////////////////////////
		//  INTERNALS
		//

		private static function isWithinTemplateRoot( dir:File, root:File ):Boolean
		{
			// Resolve to native paths with a trailing separator to avoid
			// prefix collisions (e.g. /foo/bar vs /foo/bar-extra)
			var rootPath:String = root.nativePath;
			if (rootPath.charAt( rootPath.length - 1 ) != File.separator)
				rootPath += File.separator;

			var dirPath:String = dir.nativePath;
			if (dirPath.charAt( dirPath.length - 1 ) != File.separator)
				dirPath += File.separator;

			return dirPath == rootPath || dirPath.indexOf( rootPath ) == 0;
		}


		private function onOutputData( event:ProgressEvent ):void
		{
			var data:String = _process.standardOutput.readUTFBytes( _process.standardOutput.bytesAvailable );
			Log.d( TAG, data );
			APM.io.writeLine( data );
		}


		private function onErrorData( event:ProgressEvent ):void
		{
			var data:String = _process.standardError.readUTFBytes( _process.standardError.bytesAvailable );
			Log.d( TAG, "STDERR: " + data );
			_stdErr += data;
		}


		private function onExit( event:NativeProcessExitEvent ):void
		{
			Log.d( TAG, "Process exited with: " + event.exitCode );
			if (event.exitCode == 0)
			{
				APM.io.writeResult( true, _label + " script completed" );
				complete();
			}
			else
			{
				var errMsg:String = _label + " script failed (exit " + event.exitCode + ")";
				if (_stdErr.length > 0) errMsg += "\n" + _stdErr;
				APM.io.writeError( TAG, errMsg );
				failure( errMsg );
			}
		}


		private function onIOError( event:IOErrorEvent ):void
		{
			Log.d( TAG, "IOError: " + event.toString() );
			failure( "IOError running " + _label + " script: " + event.toString() );
		}

	}
}
