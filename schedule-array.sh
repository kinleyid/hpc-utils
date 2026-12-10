#!/bin/bash

n_args=$(echo $@ | wc -w)
if [[ $n_args -eq 0 ]]; then
    echo "Schedule an array job as follows:"
    echo "  bash schedule-array.sh [--max=<n>] [sbatch args] -- script.sh arg1 arg2 -- e1 e2 e3"
    echo "This will cause the following commands to be scheduled in a slurm job array:"
    echo "  bash script.sh arg1 arg2 e1"
    echo "  bash script.sh arg1 arg2 e2"
    echo "  bash script.sh arg1 arg2 e3"
    echo "With a maximum of <n> (default 8) jobs running simultaneously"
    exit 1
fi

first_arg=$1
if [ "$first_arg" = "--run-task" ]; then
    # We're actually running the job
    # 1th arg will be out_dir
    out_dir=$2
    shift 2
    echo $out_dir
    echo $@
else
    # We're only scheduling the job
    # Get location of this very file---we'll need to call it recursively, and we'll need to know where to store output
    this_script=$(realpath $0)
    script_dir=$(dirname $this_script)
    out_dir=${script_dir}/slurm-output
    mkdir -p $out_dir
    echo "Output will be in ${out_dir}"

    # Differentiate args to sbatch vs the remainder of the command
    sbatch_args=""
    max_jobs=8 # Default
    cpus_per_task=1 # Default
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --max=*)
                max_jobs="${1#--max=}"
                ;;
            --output=*|--job-name=*)
                echo "Note: ${1%%=*} is set by this script and will be ignored" >&2 ;;
            --cpus-per-task=*)
                # Overwrite default
                cpus_per_task="${1#--cpus-per-task=}"
                ;;
            --)
                # Done
                shift
                break
                ;;
            *)
                # An arg to sbatch
                sbatch_args="${sbatch_args} $1"
                ;;
        esac
        shift
    done
    sbatch_args="${sbatch_args} --cpus-per-task=${cpus_per_task}"
    echo "Args to sbatch: ${sbatch_args}"
    echo "Max. jobs:  ${max_jobs}"
fi

# Differentiate command to bash vs array 
cmd=""
arr=""
dd=0 # Double dash encountered yet?
for arg in $@; do
    if [ $dd -eq 0 ]; then
        if [ "$arg" = "--" ]; then
            dd=1
        else
            cmd="$cmd $arg"
        fi
    else
        arr="$arr $arg"
    fi
done

if [[ $dd -eq 0 ]]; then
    echo "No -- separator detected."
    echo "Did you remember to separate the array from the rest of the command with -- ?"
    exit 1
fi

if [ "$first_arg" = "--run-task" ]; then
    # Run job

    # Get current value of array
    arr=($arr)
    arr_val=${arr[$SLURM_ARRAY_TASK_ID]}
    # Create name for log file
    log_name="${out_dir}/$(echo $cmd | sed 's/[^a-zA-Z0-9._-]/_/g')_${arr_val}_${SLURM_ARRAY_JOB_ID}_${SLURM_ARRAY_TASK_ID}.log"
    # Put a timestamp in the log file
    # This is important because slurm can restart jobs. If this happens,
    # we want to be able to look at the log and see the output from all
    # runs, not just the most recent run that overwrote any previous ones.
    echo ":::: NOTE FROM schedule-array.sh: Starting job at $(date) on ${SLURMD_NODENAME}" >> $log_name
    # Run command
    bash $cmd $arr_val >> $log_name 2>&1
else
    # Build index, then run job
    arr_len=$(echo $arr | wc -w)
    max_idx=$((arr_len - 1))
    # Set name for job
    job_name=""
    for item in $cmd
    do
        job_name="${job_name}_$(basename ${item})"
    done
    echo "Job name is $job_name"
    sbatch --array=0-$max_idx%${max_jobs} $sbatch_args --output=/dev/null --job-name=${job_name} $this_script --run-task $out_dir $cmd -- $arr
fi

