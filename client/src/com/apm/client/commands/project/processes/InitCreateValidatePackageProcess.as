/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		7/12/2026
 */
package com.apm.client.commands.project.processes
{
	import com.apm.client.commands.packages.processes.PackageExtractDefinitionProcess;
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessBase;
	import com.apm.client.processes.ProcessQueue;
	import com.apm.data.packages.PackageDefinition;
	import com.apm.data.packages.PackageDefinitionFile;
	import com.apm.data.packages.PackageDependency;
	import com.apm.data.project.CreateProjectData;


	/**
	 * Extracts package.json from an .airpackage archive, validates that its type
	 * is "template", and populates CreateProjectData with its metadata and dependencies.
	 */
	public class InitCreateValidatePackageProcess extends ProcessBase
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "InitCreateValidatePackageProcess";


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _data:CreateProjectData;


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		public function InitCreateValidatePackageProcess( data:CreateProjectData )
		{
			super();
			_data = data;
		}


		override public function start( completeCallback:Function = null, failureCallback:Function = null ):void
		{
			super.start( completeCallback, failureCallback );

			if (_data.archiveFile == null || !_data.archiveFile.exists)
			{
				failure( "Template package file does not exist" );
				return;
			}

			Log.d( TAG, "start(): " + _data.archiveFile.nativePath );

			var packageDefFile:PackageDefinitionFile = new PackageDefinitionFile();
			var queue:ProcessQueue = new ProcessQueue();
			queue.addProcess( new PackageExtractDefinitionProcess( packageDefFile, _data.archiveFile ) );

			queue.start(
					function ():void
					{
						if (packageDefFile.packageDef.type != PackageDefinition.TYPE_TEMPLATE)
						{
							failure( "Package '" + packageDefFile.packageDef.identifier + "' is of type '"
									+ packageDefFile.packageDef.type + "', expected '" + PackageDefinition.TYPE_TEMPLATE + "'" );
							return;
						}

						_data.packageDefinitionFile = packageDefFile;
						_data.sourceDescription = packageDefFile.packageDef.identifier;
						for each (var dep:PackageDependency in packageDefFile.dependencies)
						{
							_data.dependencies.push( dep );
						}

						complete();
					},
					function ( error:String ):void
					{
						failure( error );
					}
			);
		}

	}
}
