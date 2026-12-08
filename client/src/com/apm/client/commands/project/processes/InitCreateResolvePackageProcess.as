/**
 * @author 		Michael Archbold (https://michaelarchbold.com)
 * @created		7/12/2026
 */
package com.apm.client.commands.project.processes
{
	import com.apm.SemVerRange;
	import com.apm.client.APM;
	import com.apm.client.commands.packages.processes.DownloadPackageProcess;
	import com.apm.client.logging.Log;
	import com.apm.client.processes.ProcessBase;
	import com.apm.client.repositories.PackageResolver;
	import com.apm.data.packages.PackageDefinition;
	import com.apm.data.packages.PackageVersion;
	import com.apm.data.project.CreateProjectData;
	import com.apm.data.user.PackageCache;
	import com.apm.remote.repository.RepositoryQueryOptions;


	/**
	 * Resolves a template package version from the repository and queues
	 * DownloadPackageProcess (without creating apm_packages/ in the working directory).
	 */
	public class InitCreateResolvePackageProcess extends ProcessBase
	{
		////////////////////////////////////////////////////////
		//  CONSTANTS
		//

		private static const TAG:String = "InitCreateResolvePackageProcess";


		////////////////////////////////////////////////////////
		//  VARIABLES
		//

		private var _data:CreateProjectData;


		////////////////////////////////////////////////////////
		//  FUNCTIONALITY
		//

		public function InitCreateResolvePackageProcess( data:CreateProjectData )
		{
			super();
			_data = data;
		}


		override public function start( completeCallback:Function = null, failureCallback:Function = null ):void
		{
			super.start( completeCallback, failureCallback );

			Log.d( TAG, "start(): " + _data.packageIdentifier + "@" + _data.version );

			APM.io.showSpinner( "Finding template package: " + _data.packageIdentifier );

			var options:RepositoryQueryOptions = _data.queryOptions != null
					? _data.queryOptions.clone()
					: (PackageResolver.instance.getDefaultQueryOptions() != null
							? PackageResolver.instance.getDefaultQueryOptions().clone()
							: new RepositoryQueryOptions());
			options.setType( PackageDefinition.TYPE_TEMPLATE );

			PackageResolver.instance.getPackageVersion(
					_data.packageIdentifier,
					SemVerRange.fromString( _data.version ),
					null,
					options,
					function ( success:Boolean, packageDefinition:PackageDefinition ):void
					{
						var foundVersion:Boolean = success
								&& packageDefinition != null
								&& packageDefinition.versions.length > 0;

						APM.io.stopSpinner(
								foundVersion,
								foundVersion
										? "Found: " + packageDefinition.toString()
										: "No template package found: " + _data.packageIdentifier
						);

						if (!foundVersion)
						{
							failure( "Could not find template package: " + _data.packageIdentifier );
							return;
						}

						if (packageDefinition.type != PackageDefinition.TYPE_TEMPLATE)
						{
							failure( "Package '" + packageDefinition.identifier + "' is of type '"
									+ packageDefinition.type + "', expected '" + PackageDefinition.TYPE_TEMPLATE + "'" );
							return;
						}

						var packageVersion:PackageVersion = packageDefinition.versions[ 0 ];
						_data.packageVersion = packageVersion;

						var cache:PackageCache = new PackageCache( APM.config.airSdkCacheDirectory );
						_data.archiveFile = cache.getPackageFile( packageVersion );

						processQueue.addProcessToStart( new DownloadPackageProcess( packageVersion, false ) );
						complete();
					}
			);
		}

	}
}
